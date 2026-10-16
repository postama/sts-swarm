"""A scripted enemy can recover once when its HP first reaches zero."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Resource, Target, Trigger, new_game, step
from spire_rl.game.definitions import EnemyDefinition, ScriptedEnemyMove
from spire_rl.game.engine import _resolve


ENEMY = EnemyDefinition("test-first-defeat-phase", 10, 0,
                        on_first_defeat_effects=(
                            Effect(EffectType.HEAL, 4, Target.ENEMY),
                            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
                            Effect(EffectType.CLEAR_WEAK, 0, Target.ENEMY),
                            Effect(EffectType.CLEAR_VULNERABLE, 0, Target.ENEMY),
                        ))


def test_damage_first_defeat_recovers_once_and_clears_statuses():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_weak = 2
    state.enemy_vulnerable = 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_strength, state.enemy_weak,
            state.enemy_vulnerable, state.enemy_first_defeat_used) == (4, 1, 0, 0, True)
    assert state.winner is None
    clone = state.clone()
    assert clone.enemy_first_defeat_used
    _resolve(clone, Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY))
    assert (clone.enemy_hp, clone.winner) == (0, "player")
    assert state.enemy_hp == 4


def test_poison_can_trigger_first_defeat_recovery():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_poison = 10
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_first_defeat_used) == (4, True)


def test_first_defeat_requires_healing_and_is_encoded():
    with pytest.raises(ValueError, match="begin with enemy healing"):
        EnemyDefinition("invalid-phase", 10, 0, on_first_defeat_effects=(
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),))
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 135 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.resource == Resource.ENEMY_PHASE for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.target == Target.ENEMY for token in tokens)
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)


def test_first_defeat_can_immediately_set_next_phase_intent():
    enemy = EnemyDefinition("phase-intent", 10, 0, scripted_moves=(
        ScriptedEnemyMove("opening", (Effect(EffectType.DEAL_DAMAGE, 1,
                                              Target.PLAYER),)),
        ScriptedEnemyMove("second", (Effect(EffectType.DEAL_DAMAGE, 3,
                                             Target.PLAYER),), next_move_index=1),
    ), on_first_defeat_effects=(Effect(EffectType.HEAL, 10, Target.ENEMY),),
        on_first_defeat_next_move_index=1)
    state = new_game(deck=(), enemy=enemy)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_move_index, state.enemy_attack) == (10, 1, 3)
    clone = state.clone()
    assert clone.enemy_forced_move_index == 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_move_index) == (27, 1)
    tokens = mechanic_tokens(enemy)
    assert any(token.kind == 175 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.amount == math.log1p(2) for token in tokens)


def test_first_defeat_move_requires_recovery_and_valid_index():
    with pytest.raises(ValueError, match="first-defeat move"):
        EnemyDefinition("invalid", 10, 0, on_first_defeat_next_move_index=0)
    with pytest.raises(ValueError, match="first-defeat move"):
        EnemyDefinition("invalid", 10, 0,
                        on_first_defeat_effects=(Effect(EffectType.HEAL, 10,
                                                        Target.ENEMY),),
                        on_first_defeat_next_move_index=0)
