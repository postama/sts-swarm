"""Attacking allies can receive a power that conditionally spends Vulnerable."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PowerDefinition,
                           Resource, Target, Trigger, TriggeredEffect, new_game)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _resolve, _set_enemy_move_for_roll


WATCH = PowerDefinition("watch_test", (), (
    TriggeredEffect(Trigger.ENEMY_TURN, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
    )),
))
ATTACKER = EnemyDefinition("attacker", 8, 0, moves=(
    EnemyMove("bite", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))
IDLER = EnemyDefinition("idler", 8, 0, moves=(
    EnemyMove("wait", (1, 2, 3, 4, 5, 6), ()),
))


def test_power_targets_only_other_enemies_with_attack_intents():
    state = new_game(deck=(), enemies=(EnemyDefinition("source", 8, 0),
                                       ATTACKER, IDLER))
    _resolve(state, Effect(EffectType.APPLY_POWER, 1,
                           Target.OTHER_ATTACKING_ENEMIES, power=WATCH))
    assert WATCH.key not in state.enemy_power_stacks
    state.switch_enemy(1)
    assert state.enemy_power_stacks[WATCH.key] == 1
    state.switch_enemy(2)
    assert WATCH.key not in state.enemy_power_stacks


def test_conditional_vulnerable_reduction_uses_current_intent():
    effect = Effect(EffectType.REDUCE_VULNERABLE, 1, Target.PLAYER,
                    requires_enemy_attacking=True)
    state = new_game(deck=(), enemy=ATTACKER)
    state.player_vulnerable = 2
    _resolve(state, effect)
    assert state.player_vulnerable == 1
    _set_enemy_move_for_roll(state, 1)
    _resolve(state, effect)
    assert state.player_vulnerable == 0
    idle = new_game(deck=(), enemy=IDLER)
    idle.player_vulnerable = 2
    _resolve(idle, effect)
    assert idle.player_vulnerable == 2


def test_vulnerable_reduction_and_condition_are_encoded():
    effect = Effect(EffectType.REDUCE_VULNERABLE, 1, Target.PLAYER,
                    requires_enemy_attacking=True)
    tokens = mechanic_tokens(EnemyDefinition("watcher", 8, 0, moves=(
        EnemyMove("use", (1, 2, 3, 4, 5, 6), (effect,)),
    )))
    assert any(token.effect_type == EffectType.REDUCE_VULNERABLE
               and token.resource == Resource.PLAYER_VULNERABLE
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 171 and token.resource == Resource.ENEMIES_ATTACKING
               for token in tokens)
    with pytest.raises(ValueError, match="Vulnerable reduction"):
        Effect(EffectType.REDUCE_VULNERABLE, 0, Target.PLAYER)
