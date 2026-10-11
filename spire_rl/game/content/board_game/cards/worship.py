"""Worship and upgrade; source: cards/BGPurple/BGWorship.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF,
                   x_amount_per_energy=1),)

UPGRADED = CardDefinition("BGWorship+", -1, _EFFECTS, exhaust=True, retain=True)
CARD = CardDefinition("BGWorship", -1, _EFFECTS, exhaust=True, upgrade=UPGRADED)
