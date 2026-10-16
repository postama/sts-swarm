"""Lethal rebirth can remove every enemy power and its derived counters."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target, new_game
from spire_rl.game.definitions import PowerDefinition, ScriptedEnemyMove
from spire_rl.game.engine import _resolve


MARKER = PowerDefinition("phase-marker", (), marks_first_defeat_revival=True)
CLEAR = Effect(EffectType.CLEAR_ALL_ENEMY_POWERS, 0, Target.ENEMY)


def test_clear_enemy_powers_resets_power_derived_state_but_not_block():
    state = new_game(deck=(), enemy=EnemyDefinition("enemy", 10, 0))
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=MARKER))
    state.enemy_strength = 3
    state.enemy_weak = 2
    state.enemy_vulnerable = 1
    state.enemy_poison = 4
    state.enemy_ritual = 2
    state.enemy_curl_up = 2
    state.enemy_block = 5
    _resolve(state, CLEAR)
    assert (state.enemy_strength, state.enemy_weak, state.enemy_vulnerable,
            state.enemy_poison, state.enemy_ritual, state.enemy_curl_up) == (
                0, 0, 0, 0, 0, 0)
    assert state.enemy_power_stacks == {}
    assert state.enemy_power_definitions == {}
    assert state.enemy_block == 5
    enemy = EnemyDefinition("clearing-enemy", 10, 0, scripted_moves=(
        ScriptedEnemyMove("clear", (CLEAR,)),))
    tokens = mechanic_tokens(enemy)
    assert {token.resource for token in tokens if token.kind == 179} == {
        Resource.ENEMY_STRENGTH, Resource.ENEMY_WEAK,
        Resource.ENEMY_VULNERABLE, Resource.ENEMY_POISON}


def test_clear_enemy_powers_rejects_amount_and_other_target():
    with pytest.raises(ValueError, match="enemy power clearing"):
        Effect(EffectType.CLEAR_ALL_ENEMY_POWERS, 1, Target.ENEMY)
    with pytest.raises(ValueError, match="enemy power clearing"):
        Effect(EffectType.CLEAR_ALL_ENEMY_POWERS, 0, Target.PLAYER)
