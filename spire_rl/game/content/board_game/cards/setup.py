"""Setup; source: cards/BGGreen/BGSetup.java.

The printed card permits another player to receive Energy; combat currently
models one player, matching the mod's self-targeted GainEnergyAction.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition(
    "BGSetup+", 0, (Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),),
    exhaust=True,
)
CARD = CardDefinition(
    "BGSetup", 0, (Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
    exhaust=True, upgrade=UPGRADED,
)
