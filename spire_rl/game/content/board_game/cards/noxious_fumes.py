"""Noxious Fumes and upgrade; source: cards/BGGreen/BGNoxiousFumes.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

UPGRADED = CardDefinition(
    "BGNoxiousFumes+", 1,
    (Effect(EffectType.GAIN_NOXIOUS_FUMES, 1, Target.ALL_ENEMIES),), power=True,
)
CARD = CardDefinition(
    "BGNoxiousFumes", 1,
    (Effect(EffectType.GAIN_NOXIOUS_FUMES, 1, Target.ENEMY),),
    power=True, upgrade=UPGRADED,
)
