"""Wish and upgrade. Source: cards/BGPurple/BGWish.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from .become_almighty import CARD as ALMIGHTY, UPGRADED as ALMIGHTY_PLUS
from .fame_and_fortune import CARD as FAME, UPGRADED as FAME_PLUS
from .live_forever import CARD as LIVE, UPGRADED as LIVE_PLUS


UPGRADED = CardDefinition("BGWish+", 3, (
    Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
           options=(ALMIGHTY_PLUS, LIVE_PLUS, FAME_PLUS)),
), exhaust=True)

CARD = CardDefinition("BGWish", 3, (
    Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
           options=(ALMIGHTY, LIVE, FAME)),
), exhaust=True, upgrade=UPGRADED)
