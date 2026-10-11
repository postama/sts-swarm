"""Reach Heaven and upgrade; source: cards/BGPurple/BGReachHeaven.java."""

from ....definitions import CardDefinition, Effect, EffectType, Resource, Target


UPGRADED = CardDefinition("BGReachHeaven+", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           scaling_resource=Resource.MIRACLES, bonus_per_resource_unit=2),
))

CARD = CardDefinition("BGReachHeaven", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           scaling_resource=Resource.MIRACLES, bonus_per_resource_unit=1),
), upgrade=UPGRADED)
