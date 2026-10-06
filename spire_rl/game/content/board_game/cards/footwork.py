"""Footwork and upgrade; source: cards/BGGreen/BGFootwork.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_DEXTERITY, 1, Target.SELF),)

UPGRADED = CardDefinition("BGFootwork+", 2, _EFFECTS, power=True, retain=True)
CARD = CardDefinition("BGFootwork", 2, _EFFECTS, power=True, upgrade=UPGRADED)
