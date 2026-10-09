"""Well-Laid Plans; source: cards/BGGreen/BGWellLaidPlans.java.

The mod applies the base game's RetainCardPower, represented here because it
has no separate board-game-mod power source.
"""

from ....definitions import (CardDefinition, Effect, EffectType, PowerDefinition,
                             Target)


POWER = PowerDefinition(
    "RetainCard",
    (Effect(EffectType.GAIN_CHOSEN_RETAIN, 1, Target.SELF),),
)

UPGRADED = CardDefinition(
    "BGWellLaidPlans+", 1,
    (Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),),
    power=True,
)
CARD = CardDefinition(
    "BGWellLaidPlans", 1,
    (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),),
    power=True, upgrade=UPGRADED,
)
