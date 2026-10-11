"""Sands of Time and upgrade; source: cards/BGPurple/BGSandsOfTime.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSandsOfTime+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
           bonus_per_retain_in_hand=3),
), retain=True)

CARD = CardDefinition("BGSandsOfTime", 2, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
           bonus_per_retain_in_hand=2),
), retain=True, upgrade=UPGRADED)
