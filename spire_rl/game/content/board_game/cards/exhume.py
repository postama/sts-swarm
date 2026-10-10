"""Exhume and upgrade; source: cards/BGRed/BGExhume.java.

The imported game action excludes Exhume cards from its selection.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


EFFECTS = (Effect(EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND, 1, Target.SELF),)

UPGRADED = CardDefinition("BGExhume+", 0, EFFECTS, exhaust=True,
                          recoverable_from_exhaust=False, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGExhume", 1, EFFECTS, exhaust=True,
                      recoverable_from_exhaust=False, card_kind=CardKind.SKILL,
                      upgrade=UPGRADED)
