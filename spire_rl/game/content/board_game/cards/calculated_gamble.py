"""Calculated Gamble and upgrade; source: cards/BGGreen/BGCalculatedGamble.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (Effect(EffectType.DISCARD_HAND_AND_DRAW, 0, Target.SELF),)

UPGRADED = CardDefinition("BGCalculatedGamble+", 0, _EFFECTS)
CARD = CardDefinition("BGCalculatedGamble", 0, _EFFECTS, exhaust=True,
                      upgrade=UPGRADED)
