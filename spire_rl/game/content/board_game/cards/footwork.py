"""Footwork and upgrade; source: cards/BGGreen/BGFootwork.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.dexterity import POWER as DEXTERITY

_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=DEXTERITY),)

UPGRADED = CardDefinition("BGFootwork+", 2, _EFFECTS, power=True, retain=True)
CARD = CardDefinition("BGFootwork", 2, _EFFECTS, power=True, upgrade=UPGRADED)
