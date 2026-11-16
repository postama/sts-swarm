"""Writhing Mass's six die faces and Reactive power follow the source."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, WRITHING_MASS
from spire_rl.game.content.board_game.powers import REACTIVE


ATTACK = CardDefinition("writhing-mass-test-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)
DOUBLE_ATTACK = CardDefinition("writhing-mass-test-double-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), card_kind=CardKind.ATTACK)


@pytest.mark.parametrize("roll,hp_lost,enemy_block,weak,vulnerable,dazed", (
    (1, 0, 0, 0, 1, 0),
    (2, 0, 0, 0, 0, 2),
    (3, 6, 0, 0, 0, 0),
    (4, 5, 5, 0, 0, 0),
    (5, 7, 0, 0, 0, 0),
    (6, 4, 0, 1, 0, 0),
))
def test_writhing_mass_die_table(roll, hp_lost, enemy_block, weak, vulnerable, dazed):
    state = new_game(deck=(), enemy=WRITHING_MASS)
    assert state.enemy_hp == 27
    assert state.enemy_power_stacks[REACTIVE.key] == 1
    state.enemy_move_index = roll - 1
    after = step(state, EndTurn())
    assert (after.player_hp, after.enemy_block) == (30 - hp_lost, enemy_block)
    assert (after.player_weak, after.player_vulnerable) == (weak, vulnerable)
    assert sum(zone.count("BGDazed") for zone in
               (after.hand, after.draw_pile, after.discard_pile,
                after.exhaust_pile)) == dazed


def test_writhing_mass_reacts_to_surviving_normal_hit():
    state = new_game(seed=8, deck=(), cards={ATTACK.key: ATTACK},
                     enemy=WRITHING_MASS)
    state.hand = [ATTACK.key]
    expected = state.clone()
    expected_roll = int(expected.rng.random() * 6) + 1
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 25
    assert after.enemy_roll == expected_roll
    assert after.enemy_move_index == expected_roll - 1
    assert after.rng.state == expected.rng.state


def test_writhing_mass_rerolls_after_each_surviving_hit_in_one_attack():
    state = new_game(seed=8, deck=(), cards={DOUBLE_ATTACK.key: DOUBLE_ATTACK},
                     enemy=WRITHING_MASS)
    state.hand = [DOUBLE_ATTACK.key]
    expected = state.clone()
    expected.rng.random()
    final_roll = int(expected.rng.random() * 6) + 1
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 23
    assert after.enemy_roll == final_roll
    assert after.rng.state == expected.rng.state


def test_writhing_mass_die_one_acts_after_an_ally_attack():
    ally = EnemyDefinition("mass_ally", 5, 2)
    state = new_game(deck=(), enemies=(WRITHING_MASS, ally))
    state.enemy_move_index = 0
    after = step(state, EndTurn())
    assert (after.player_hp, after.player_vulnerable) == (28, 1)


def test_writhing_mass_semantics_include_moves_and_reaction():
    assert ENEMIES[WRITHING_MASS.key] is WRITHING_MASS
    tokens = mechanic_tokens(WRITHING_MASS)
    assert {int(token.amount) for token in tokens if token.kind == 14} == set(range(1, 7))
    assert any(token.trigger == Trigger.ENEMY_NONLETHAL_NORMAL_HP_LOST
               for token in tokens)
    assert any(token.effect_type == EffectType.REROLL_ENEMY_DIE for token in tokens)
    assert WRITHING_MASS.moves[0].acts_last
    assert WRITHING_MASS.moves[0].effects[0].target == Target.ALL_PLAYERS
    assert WRITHING_MASS.moves[1].effects[0].target == Target.ALL_PLAYERS
    assert any(token.kind == 296 for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(WRITHING_MASS).shape == (64,)
