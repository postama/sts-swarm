"""Apotheosis and upgrade; Source: cards/BGColorless/BGApotheosis.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.apotheosis import POWER as APOTHEOSIS


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=APOTHEOSIS),)

UPGRADED = CardDefinition("BGApotheosis+", 1, _EFFECTS,
                          power=True, exhaust=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGApotheosis", 2, _EFFECTS, upgrade=UPGRADED,
                      power=True, exhaust=True, card_kind=CardKind.POWER)
