"""Brilliance and upgrade; source: cards/BGPurple/BGBrilliance.java."""

from ....definitions import CardDefinition, Effect, EffectType, Resource, Target


UPGRADED = CardDefinition("BGBrilliance+", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 3, Target.ENEMY,
           repeat_resource=Resource.MIRACLES),
))

CARD = CardDefinition("BGBrilliance", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
           repeat_resource=Resource.MIRACLES),
), upgrade=UPGRADED)
