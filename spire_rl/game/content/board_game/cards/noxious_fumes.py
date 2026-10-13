"""Noxious Fumes and upgrade; source: cards/BGGreen/BGNoxiousFumes.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.noxious_fumes import POWER as NOXIOUS_FUMES
from ..powers.noxious_fumes_aoe import POWER as NOXIOUS_FUMES_AOE

UPGRADED = CardDefinition(
    "BGNoxiousFumes+", 1,
    (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
            power=NOXIOUS_FUMES_AOE),), power=True,
)
CARD = CardDefinition(
    "BGNoxiousFumes", 1,
    (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
            power=NOXIOUS_FUMES),),
    power=True, upgrade=UPGRADED,
)
