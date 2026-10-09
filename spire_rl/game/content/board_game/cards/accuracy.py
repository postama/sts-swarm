"""Accuracy; source: cards/BGGreen/BGAccuracy.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.accuracy import POWER as ACCURACY


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ACCURACY),)

UPGRADED = CardDefinition("BGAccuracy+", 0, _EFFECTS,
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGAccuracy", 1, _EFFECTS, upgrade=UPGRADED,
                      power=True, card_kind=CardKind.POWER)
