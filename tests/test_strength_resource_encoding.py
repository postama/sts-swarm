"""Strength effects distinguish the player and enemy resources."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           Resource, Target)
from spire_rl.game.definitions import EnemyMove, PowerDefinition, Trigger


def test_player_and_enemy_strength_share_effect_with_distinct_resources():
    player = CardDefinition("player-strength", 1, (
        Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF),))
    enemy = EnemyDefinition("enemy-strength", 8, 0, moves=(EnemyMove(
        "buff", (1, 2, 3, 4, 5, 6),
        (Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY),)),))
    for entity, target, resource in ((player, Target.SELF,
                                     Resource.PLAYER_STRENGTH),
                                     (enemy, Target.ENEMY,
                                      Resource.ENEMY_STRENGTH)):
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == target
                   and token.resource == resource
                   and token.amount == math.log1p(2)
                   for token in mechanic_tokens(entity))


def test_ritual_exposes_recurring_enemy_strength_gain():
    ritual = PowerDefinition("ritual-test", (
        Effect(EffectType.GAIN_RITUAL, 2, Target.ENEMY),))
    assert any(token.effect_type == EffectType.GAIN_RITUAL
               and token.target == Target.ENEMY
               and token.trigger == Trigger.ENEMY_TURN_END_AFTER_FIRST
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(ritual))
