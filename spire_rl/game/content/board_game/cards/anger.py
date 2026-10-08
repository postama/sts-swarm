"""Anger and upgrade; source: cards/BGRed/BGAnger.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGAnger+", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
), rebound=True)
CARD = CardDefinition("BGAnger", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), rebound=True, upgrade=UPGRADED)
