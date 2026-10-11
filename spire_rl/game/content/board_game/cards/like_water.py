"""Like Water and upgrade; source: cards/BGPurple/BGLikeWater.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.like_water import POWER as LIKE_WATER


UPGRADED = CardDefinition("BGLikeWater+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=LIKE_WATER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGLikeWater", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=LIKE_WATER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
