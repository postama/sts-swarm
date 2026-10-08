"""Hologram and upgrade; source: cards/BGBlue/BGHologram.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF),
)

UPGRADED = CardDefinition("BGHologram+", 1, _EFFECTS)
CARD = CardDefinition("BGHologram", 1, _EFFECTS,
                      upgrade=UPGRADED, exhaust=True)
