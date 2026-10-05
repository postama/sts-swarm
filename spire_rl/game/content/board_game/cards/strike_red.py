"""Ironclad Strike; source: cards/BGRed/BGStrike_Red.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGStrike_R", 1, (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),)
)
