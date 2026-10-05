"""Base Swift Strike; source: cards/BGColorless/BGSwiftStrike.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition("BGSwift Strike", 0, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
