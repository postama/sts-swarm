import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EnemyDefinition, EffectType,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, HYPERBEAM
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


@pytest.mark.parametrize("card,damage", ((HYPERBEAM, 5),
                                         (HYPERBEAM.upgraded(), 7)))
def test_hyperbeam_damages_then_removes_orbs_without_evoking(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, enemy_hp=30)
    state.hand = [card.key]
    state.orbs = [LIGHTNING, FROST]
    pending = step(state, PlayCard(0))
    assert pending.orbs == [LIGHTNING, FROST]
    assert pending.enemy_hp == state.enemy_hp
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    played = step(pending, ChooseEnemyTarget(0))
    assert (played.enemy_hp, played.block, played.orbs) == (
        state.enemy_hp - damage, 0, []
    )
    assert state.orbs == [LIGHTNING, FROST]


def test_hyperbeam_encoder_preserves_area_damage_and_remove_order():
    tokens = [token for token in mechanic_tokens(HYPERBEAM)
              if token.effect_type in (EffectType.DEAL_DAMAGE,
                                       EffectType.REMOVE_ALL_ORBS)]
    assert [(token.effect_type, token.target) for token in tokens] == [
        (EffectType.DEAL_DAMAGE, Target.CHOSEN_ENEMY_ROW),
        (EffectType.REMOVE_ALL_ORBS, Target.SELF),
    ]
    assert tokens[0].amount == math.log1p(5)
    assert tokens[0].resource == Resource.ENEMY_HP


def test_hyperbeam_attack_hits_each_enemy_block_before_discarding_orbs():
    enemies = (EnemyDefinition("hyperbeam-first", 10, 0),
               EnemyDefinition("hyperbeam-second", 10, 0))
    state = new_game(deck=(), cards=CARDS, enemies=enemies, enemy_attack=0)
    state.hand = [HYPERBEAM.key]
    state.player_strength = 1
    state.enemy_members[1].block = 3
    state.orbs = [LIGHTNING, FROST]

    pending = step(state, PlayCard(0))
    assert pending.orbs == [LIGHTNING, FROST]
    result = step(pending, ChooseEnemyTarget(0))

    assert [(enemy.hp, enemy.block) for enemy in result.enemy_members] == [
        (4, 0), (7, 0)]
    assert result.orbs == []
    assert result.block == state.block


def test_hyperbeam_hits_chosen_row_and_boss_then_removes_orbs_once():
    enemies = tuple(EnemyDefinition(f"hyperbeam-{index}", 12, 0)
                    for index in range(4))
    for card, damage in ((HYPERBEAM, 5), (HYPERBEAM.upgraded(), 7)):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.orbs = [LIGHTNING, FROST]
        pending = step(state, PlayCard(0))
        assert pending.orbs == [LIGHTNING, FROST]
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        result = step(pending, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in result.enemy_members] == [
            12, 12 - damage, 12 - damage, 12 - damage]
        assert result.orbs == []
        assert state.orbs == [LIGHTNING, FROST]
