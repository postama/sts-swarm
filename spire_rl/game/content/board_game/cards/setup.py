"""Setup; source: cards/BGGreen/BGSetup.java.

The printed card permits any player to receive Energy; the pinned mod's
GainEnergyAction targets self.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGSetup+", 0, (Effect(EffectType.GAIN_ENERGY, 2, Target.ANY_PLAYER),),
    exhaust=True,
)
CARD = CardDefinition(
    "BGSetup", 0, (Effect(EffectType.GAIN_ENERGY, 1, Target.ANY_PLAYER),),
    exhaust=True, upgrade=UPGRADED,
)
