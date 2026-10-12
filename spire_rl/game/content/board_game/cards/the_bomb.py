"""The Bomb and upgrade. Source: cards/BGColorless/BGTheBomb.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.the_bomb import POWER, UPGRADED_POWER


UPGRADED = CardDefinition("BGThe Bomb+", 2, (
    Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF,
           power=UPGRADED_POWER),
), power=True)

CARD = CardDefinition("BGThe Bomb", 2, (
    Effect(EffectType.APPLY_TIMED_POWER, 3, Target.SELF, power=POWER),
), power=True, upgrade=UPGRADED)
