"""Enemy-owned defeat effects fire once, after any first-defeat recovery."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, new_game, step)


SPORE = PowerDefinition("test_spore", (), (
    TriggeredEffect(Trigger.ENEMY_DEFEATED, 1.0, (
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
    ), requires_other_living_enemy=True),
))
STRIKE = CardDefinition("test_defeat_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))


def _enemy(hp=3, *, recover=False):
    return EnemyDefinition("spore_owner", hp, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SPORE),
    ), on_first_defeat_effects=(
        (Effect(EffectType.HEAL, 2, Target.ENEMY),) if recover else ()))


def test_defeat_power_fires_once_only_when_combat_continues():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=(
        _enemy(), EnemyDefinition("ally", 5, 0)))
    state.hand = [STRIKE.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_vulnerable) == (0, 1)
    assert result.enemy_death_triggered
    assert not result.terminal
    assert state.player_vulnerable == 0
    solo = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=_enemy())
    solo.hand = [STRIKE.key]
    finished = step(solo, PlayCard(0))
    assert finished.terminal and finished.player_vulnerable == 0


def test_first_defeat_recovery_precedes_death_effect():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=(
        _enemy(recover=True), EnemyDefinition("ally", 5, 0)))
    state.hand = [STRIKE.key]
    survived = step(state, PlayCard(0))
    assert (survived.enemy_hp, survived.player_vulnerable) == (2, 0)
    survived.hand = [STRIKE.key]
    defeated = step(survived, PlayCard(0))
    assert (defeated.enemy_hp, defeated.player_vulnerable) == (0, 1)


def test_other_living_enemy_condition_is_encoded():
    tokens = mechanic_tokens(SPORE)
    assert any(token.kind == 162 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.resource == Resource.LIVING_ENEMIES
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(SPORE).shape == (64,)
    with pytest.raises(ValueError, match="other living enemy"):
        TriggeredEffect(Trigger.TURN_START, 1.0, (),
                        requires_other_living_enemy=True)
