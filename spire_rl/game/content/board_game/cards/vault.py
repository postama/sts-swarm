"""Vault and upgrade; source: cards/BGPurple/BGVault.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


EFFECTS = (
    Effect(EffectType.DISCARD_NON_RETAIN_HAND, 0, Target.SELF),
    Effect(EffectType.DRAW_CARDS, 5, Target.SELF),
    Effect(EffectType.GAIN_ENERGY, 3, Target.SELF),
)


UPGRADED = CardDefinition("BGVault+", 2, EFFECTS, exhaust=True)
CARD = CardDefinition("BGVault", 3, EFFECTS, exhaust=True, upgrade=UPGRADED)
