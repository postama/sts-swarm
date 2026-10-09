"""A Thousand Cuts; source: cards/BGGreen/BGAThousandCuts.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.a_thousand_cuts import POWER


UPGRADED = CardDefinition(
    "BGAThousandCuts+", 2,
    (Effect(EffectType.APPLY_POWER, 7, Target.SELF, power=POWER),),
    power=True,
)
CARD = CardDefinition(
    "BGAThousandCuts", 2,
    (Effect(EffectType.APPLY_POWER, 5, Target.SELF, power=POWER),),
    power=True, upgrade=UPGRADED,
)
