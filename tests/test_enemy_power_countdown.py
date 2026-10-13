"""An enemy countdown decreases once per turn and holds at one."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PowerDefinition, Resource,
                           Target, Trigger, new_game, step)
from spire_rl.game.engine import _resolve


COUNTDOWN = PowerDefinition("countdown", (), max_stacks=3,
                            decrement_stacks_on_enemy_turn_end=True)


def test_enemy_countdown_decreases_and_stays_at_one():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 3, Target.ENEMY,
                           power=COUNTDOWN))
    assert state.enemy_power_stacks[COUNTDOWN.key] == 3
    state = step(state, EndTurn())
    assert state.enemy_power_stacks[COUNTDOWN.key] == 2
    state = step(state, EndTurn())
    assert state.enemy_power_stacks[COUNTDOWN.key] == 1
    state = step(state, EndTurn())
    assert state.enemy_power_stacks[COUNTDOWN.key] == 1


def test_countdown_is_visible_to_shared_encoder():
    tokens = mechanic_tokens(COUNTDOWN)
    assert any(token.kind == 144 and token.trigger == Trigger.ENEMY_TURN_END
               and token.resource == Resource.TURN_NUMBER
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(COUNTDOWN).shape == (16,)


def test_countdown_and_defeat_on_expiry_are_distinct_mechanics():
    with pytest.raises(ValueError):
        PowerDefinition("bad-countdown", (),
                        decrement_stacks_on_enemy_turn_end=True,
                        defeat_enemy_when_stacks_expire=True)
