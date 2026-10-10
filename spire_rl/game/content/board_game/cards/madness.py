"""Madness and upgrade; source: cards/BGColorless/BGMadness.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.free_card import POWER as FREE_CARD


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=FREE_CARD),)

UPGRADED = CardDefinition("BGMadness+", 0, _EFFECTS,
                          card_kind=CardKind.SKILL, exhaust=True, retain=True)
CARD = CardDefinition("BGMadness", 0, _EFFECTS,
                      card_kind=CardKind.SKILL, exhaust=True, upgrade=UPGRADED)
