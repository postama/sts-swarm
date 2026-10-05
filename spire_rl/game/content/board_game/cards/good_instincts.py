"""Base Good Instincts; source: cards/BGColorless/BGGoodInstincts.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGGood Instincts", 0, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
