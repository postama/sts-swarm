"""Study and upgrade; source: cards/BGPurple/BGStudy.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.study import POWER


_EFFECTS = (Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),)

UPGRADED = CardDefinition("BGStudy+", 1, _EFFECTS,
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGStudy", 2, _EFFECTS, upgrade=UPGRADED,
                      power=True, card_kind=CardKind.POWER)
