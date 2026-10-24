"""Pinned sources: BGSlimeBoss.java, BGExordium.java, and BGSplitPower.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, SLIME_BOSS_VARIANTS
from spire_rl.game.content.board_game.enemies.slime_boss import make_slime_boss


LETHAL = CardDefinition("slime_boss_test_lethal", 0, (
    Effect(EffectType.DEAL_DAMAGE, 30, Target.ENEMY),
))


def test_slime_boss_source_hp_move_order_and_status_amounts():
    assert {enemy.key for enemy in SLIME_BOSS_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in SLIME_BOSS_VARIANTS] == [22, 23]
    assert [move.key for move in SLIME_BOSS_VARIANTS[0].scripted_moves] == [
        "sticky", "tackle", "slam",
    ]
    assert SLIME_BOSS_VARIANTS[0].scripted_moves[0].effects[0].amount == 3
    assert SLIME_BOSS_VARIANTS[1].scripted_moves[0].effects[0].amount == 4
    for variant in SLIME_BOSS_VARIANTS:
        assert all(effect.target == Target.ALL_PLAYERS
                   for move in variant.scripted_moves
                   for effect in move.effects)
    assert SLIME_BOSS_VARIANTS[0].on_lethal_move.effects[-1].type == EffectType.DEFEAT_SELF
    with pytest.raises(ValueError, match="ascension"):
        make_slime_boss(21)


def test_slime_boss_cycles_status_tackle_and_slam():
    state = new_game(deck=(), enemy=SLIME_BOSS_VARIANTS[0], player_hp=30)
    sticky = step(state, EndTurn())
    assert sticky.player_hp == 30
    assert (sticky.hand + sticky.draw_pile + sticky.discard_pile).count("BGSlimed") == 3
    tackled = step(sticky, EndTurn())
    assert tackled.player_hp == 27
    assert (tackled.hand + tackled.draw_pile + tackled.discard_pile).count("BGSlimed") == 5
    slammed = step(tackled, EndTurn())
    assert slammed.player_hp == 21
    assert slammed.enemy_move_index == 0


def test_lethal_split_summons_three_children_without_early_victory():
    state = new_game(seed=5, deck=(), cards={LETHAL.key: LETHAL},
                     enemy=SLIME_BOSS_VARIANTS[0], player_hp=30)
    state.hand = [LETHAL.key]
    pending = step(state, PlayCard(0))
    assert pending.enemy_hp == 0 and pending.enemy_pending_lethal_move
    assert not pending.terminal
    split = step(pending, EndTurn())
    assert not split.terminal
    assert split.player_hp == 30
    assert split.living_enemy_indices() == (1, 2, 3)
    assert split.enemy_members[0].hp == 0
    keys = [member.definition.key for member in split.enemy_members[1:]]
    assert keys[0].startswith("BGAcidSlime_L_hard_")
    assert keys[1].startswith("BGAcidSlime_M_")
    assert keys[2].startswith("BGSpikeSlime_M_")
    assert [member.hp for member in split.enemy_members[1:]] == [12, 5, 5]
    for enemy_index in (1, 2, 3):
        split.hand = [LETHAL.key]
        split = step(split, PlayCard(0, enemy_index=enemy_index))
        assert split.terminal == (enemy_index == 3)
    assert split.winner == "player"


def test_slime_boss_model_input_includes_split_children_and_statuses():
    tokens = mechanic_tokens(SLIME_BOSS_VARIANTS[0])
    assert any(token.kind == 169 and token.trigger == Trigger.LETHAL_HP_LOSS
               for token in tokens)
    assert sum(token.effect_type == EffectType.SUMMON_ENEMY for token in tokens) == 3
    assert any(token.effect_type == EffectType.ADD_TO_DISCARD
               and token.amount == math.log1p(3)
               and token.target == Target.ALL_PLAYERS for token in tokens)
    late_tokens = mechanic_tokens(SLIME_BOSS_VARIANTS[1])
    assert any(token.kind == 297 and token.target == Target.ENEMY
               for token in late_tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY
               and token.amount == math.log1p(1) for token in late_tokens)
    assert SemanticEntityEncoder()(SLIME_BOSS_VARIANTS[0]).shape == (64,)


def test_ascension_ten_split_adds_strength_to_large_slime_only():
    state = new_game(seed=5, deck=(), cards={LETHAL.key: LETHAL},
                     enemy=SLIME_BOSS_VARIANTS[1], player_hp=30)
    state.hand = [LETHAL.key]
    pending = step(state, PlayCard(0))
    split = step(pending, EndTurn())
    assert [member.strength for member in split.enemy_members[1:]] == [2, 0, 0]
    assert split.enemy_members[1].definition.key.startswith("BGAcidSlime_L_hard_")
