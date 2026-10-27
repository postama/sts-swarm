"""Weak and Vulnerable effects identify the affected side's status resource."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, Resource, Target


def test_applied_weak_and_vulnerable_use_target_specific_resources():
    for effect_type, player_resource, enemy_resource in (
        (EffectType.APPLY_WEAK, Resource.PLAYER_WEAK, Resource.ENEMY_WEAK),
        (EffectType.APPLY_VULNERABLE, Resource.PLAYER_VULNERABLE,
         Resource.ENEMY_VULNERABLE),
    ):
        for target, resource in ((Target.PLAYER, player_resource),
                                 (Target.ENEMY, enemy_resource),
                                 (Target.ALL_ENEMIES, enemy_resource)):
            effect = Effect(effect_type, 2, target)
            card = CardDefinition("status-test", 1, (effect,))
            assert any(token.effect_type == effect_type
                       and token.target == target
                       and token.resource == resource
                       and token.amount == math.log1p(2)
                       for token in mechanic_tokens(card))


def test_cleared_status_uses_the_same_resource_as_application():
    for effect_type, target, resource in (
        (EffectType.CLEAR_WEAK, Target.PLAYER, Resource.PLAYER_WEAK),
        (EffectType.CLEAR_WEAK, Target.ENEMY, Resource.ENEMY_WEAK),
        (EffectType.CLEAR_VULNERABLE, Target.PLAYER, Resource.PLAYER_VULNERABLE),
        (EffectType.CLEAR_VULNERABLE, Target.ENEMY, Resource.ENEMY_VULNERABLE),
    ):
        card = CardDefinition("clear-status-test", 1, (
            Effect(effect_type, 0, target),))
        assert any(token.effect_type == effect_type
                   and token.resource == resource
                   for token in mechanic_tokens(card))
