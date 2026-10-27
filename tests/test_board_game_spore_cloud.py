"""Pinned source: powers/BGSporeCloudPower.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, SPORE_CLOUD


STRIKE = CardDefinition("spore_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))
OWNER = EnemyDefinition("spore_test_owner", 3, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=SPORE_CLOUD),
))


def test_spore_cloud_applies_vulnerable_only_if_an_enemy_survives():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=(
        OWNER, EnemyDefinition("ally", 5, 0)))
    state.hand = [STRIKE.key]
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.player_vulnerable) == (0, 1)
    solo = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemy=OWNER)
    solo.hand = [STRIKE.key]
    assert step(solo, PlayCard(0)).player_vulnerable == 0


def test_spore_cloud_stacks_scale_vulnerable_on_owner_death():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=(
        OWNER, EnemyDefinition("ally", 5, 0)))
    state.enemy_power_stacks[SPORE_CLOUD.key] = 2
    state.hand = [STRIKE.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_vulnerable) == (0, 2)


def test_spore_cloud_definition_exposes_timing_and_survivor_condition():
    assert POWERS[SPORE_CLOUD.key] is SPORE_CLOUD
    tokens = mechanic_tokens(SPORE_CLOUD)
    assert any(token.trigger == Trigger.ENEMY_DEFEATED for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE
               and token.target == Target.PLAYER
               and token.resource == Resource.PLAYER_VULNERABLE
               and token.amount == math.log1p(1)
               for token in tokens)
    assert any(token.kind == 162 and token.resource == Resource.LIVING_ENEMIES
               for token in tokens)
