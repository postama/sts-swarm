"""Base Bludgeon; source: cards/BGRed/BGBludgeon.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGBludgeon", 3, (Effect(EffectType.DEAL_DAMAGE, 7, Target.ENEMY),))
