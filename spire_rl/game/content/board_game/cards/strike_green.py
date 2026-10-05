"""Source: cards/BGGreen/BGStrike_Green.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGStrike_G", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
