"""A boss can gain Strength from the Power cards played in this combat."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target, new_game
from spire_rl.game.definitions import ScriptedEnemyMove
from spire_rl.game.engine import _resolve


GAIN = Effect(EffectType.GAIN_STRENGTH, 0, Target.ENEMY,
              scaling_resource=Resource.POWERS_PLAYED_THIS_COMBAT,
              bonus_per_resource_unit=1, ignore_strength_cap=True)


def test_strength_uses_combat_power_count_and_preserves_magnitude():
    state = new_game(deck=(), enemy=EnemyDefinition("boss", 10, 0))
    state.powers_played_this_combat = 11
    _resolve(state, GAIN)
    assert state.enemy_strength == 11
    clone = state.clone()
    assert clone.enemy_strength == 11
    enemy = EnemyDefinition("scaling-boss", 10, 0, scripted_moves=(
        ScriptedEnemyMove("gain", (GAIN,)),))
    tokens = mechanic_tokens(enemy)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.resource == Resource.POWERS_PLAYED_THIS_COMBAT
               and token.amount == math.log1p(1) for token in tokens)


def test_strength_scaling_requires_power_count_and_enemy_target():
    with pytest.raises(ValueError, match="resource scaling"):
        Effect(EffectType.GAIN_STRENGTH, 0, Target.PLAYER,
               scaling_resource=Resource.POWERS_PLAYED_THIS_COMBAT,
               bonus_per_resource_unit=1)
    with pytest.raises(ValueError, match="resource scaling"):
        Effect(EffectType.GAIN_STRENGTH, 0, Target.ENEMY,
               scaling_resource=Resource.HAND_CARDS,
               bonus_per_resource_unit=1)


def test_strength_can_scale_with_powers_currently_in_play():
    state = new_game(deck=(), enemy=EnemyDefinition("boss", 10, 0))
    state.powers_played_this_combat = 4
    state.active_powers = ["still_active"]
    gain = Effect(EffectType.GAIN_STRENGTH, 0, Target.ENEMY,
                  scaling_resource=Resource.PLAYER_POWERS_IN_PLAY,
                  bonus_per_resource_unit=1, ignore_strength_cap=True)
    _resolve(state, gain)
    assert state.enemy_strength == 1
    state.active_powers.clear()
    _resolve(state, gain)
    assert state.enemy_strength == 1
    tokens = mechanic_tokens(EnemyDefinition("boss", 10, 0, scripted_moves=(
        ScriptedEnemyMove("gain", (gain,)),
    )))
    assert any(token.resource == Resource.PLAYER_POWERS_IN_PLAY
               and token.amount == math.log1p(1) for token in tokens)
