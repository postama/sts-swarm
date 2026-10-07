"""Capacitor and upgrade; source: cards/BGBlue/BGCapacitor.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition("BGCapacitor+", 1, (
    Effect(EffectType.INCREASE_ORB_SLOTS, 3, Target.SELF),
), power=True)
CARD = CardDefinition("BGCapacitor", 1, (
    Effect(EffectType.INCREASE_ORB_SLOTS, 2, Target.SELF),
), power=True, upgrade=UPGRADED)
