"""Demon Form and upgrade; source: cards/BGRed/BGDemonForm.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.GAIN_DEMON_FORM, 1, Target.SELF),)

UPGRADED = CardDefinition("BGDemon Form+", 2, _EFFECTS, power=True)
CARD = CardDefinition("BGDemon Form", 3, _EFFECTS, upgrade=UPGRADED, power=True)
