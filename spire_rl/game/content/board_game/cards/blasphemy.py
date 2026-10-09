"""Blasphemy and upgrade; source: cards/BGPurple/BGBlasphemy.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.triple_attack import POWER as TRIPLE_ATTACK


_EFFECTS = (
    Effect(EffectType.EXHAUST_DRAW_PILE, 0, Target.SELF),
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=TRIPLE_ATTACK),
)

UPGRADED = CardDefinition("BGBlasphemy+", 2, _EFFECTS, exhaust=True, retain=True)
CARD = CardDefinition("BGBlasphemy", 2, _EFFECTS, exhaust=True, upgrade=UPGRADED)
