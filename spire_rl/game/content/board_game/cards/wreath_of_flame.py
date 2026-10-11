"""Wreath of Flame and upgrade; source: cards/BGPurple/BGWreathOfFlame.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (Effect(EffectType.GAIN_TEMP_STRENGTH, 0, Target.SELF,
                   x_amount_per_energy=1),)

UPGRADED = CardDefinition("BGWreathOfFlame+", -1, _EFFECTS)
CARD = CardDefinition("BGWreathOfFlame", -1, _EFFECTS, exhaust=True,
                      upgrade=UPGRADED)
