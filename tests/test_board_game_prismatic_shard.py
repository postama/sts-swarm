"""Prismatic Shard establishes a persistent two-slot Orb capacity."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, Trigger, begin_combat, equip_relic,
                           new_game, new_run, step)
from spire_rl.game.content.board_game.cards import ZAP
from spire_rl.game.content.board_game.relics import PRISMATIC_SHARD, RELICS


def test_prismatic_shard_capacity_persists_across_run_and_combat() -> None:
    state = new_run((), {}, player_hp=10, orb_slots=0)
    equipped = equip_relic(state, PRISMATIC_SHARD)
    assert equipped.orb_slots == 2
    assert begin_combat(equipped, EnemyDefinition("dummy", 5, 0)).orb_slots == 2
    assert state.orb_slots == 0
    assert equip_relic(new_run((), {}, player_hp=10, orb_slots=3),
                       PRISMATIC_SHARD).orb_slots == 3


def test_prismatic_shard_allows_channeling_when_base_has_no_slots() -> None:
    kwargs = dict(deck=(ZAP.key,), cards={ZAP.key: ZAP}, hand_size=1,
                  enemy_attack=0, orb_slots=0)
    without = step(new_game(**kwargs), PlayCard(0))
    with_shard = step(new_game(**kwargs, relics=(PRISMATIC_SHARD,)), PlayCard(0))
    assert without.orbs == []
    assert len(with_shard.orbs) == 1
    assert with_shard.orb_slots == 2


def test_prismatic_shard_excludes_defect_even_below_two_slots() -> None:
    defect = new_run((), {}, player_hp=10, orb_slots=0,
                     character=BoardGameClass.DEFECT)
    equipped = equip_relic(defect, PRISMATIC_SHARD)
    assert equipped.orb_slots == 0
    assert begin_combat(equipped, EnemyDefinition("dummy", 5, 0)).orb_slots == 0
    assert new_game(deck=(), cards={}, relics=(PRISMATIC_SHARD,), orb_slots=0,
                    character=BoardGameClass.DEFECT).orb_slots == 0
    assert new_game(deck=(), cards={}, relics=(PRISMATIC_SHARD,), orb_slots=0,
                    character=BoardGameClass.SILENT).orb_slots == 2


def test_prismatic_shard_encodes_orb_slot_resource_and_equip() -> None:
    assert RELICS[PRISMATIC_SHARD.key] is PRISMATIC_SHARD
    tokens = mechanic_tokens(PRISMATIC_SHARD)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.ENSURE_MIN_ORB_SLOTS
               and token.target == Target.SELF
               and token.resource == Resource.ORB_SLOTS for token in tokens)
    assert any(token.kind == 313
               and token.excluded_character == BoardGameClass.DEFECT
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(PRISMATIC_SHARD).shape == (16,)
