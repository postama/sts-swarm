"""Purity and upgrade; source: cards/BGColorless/BGPurity.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGPurity+", 0, (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 5, Target.SELF),
), exhaust=True)
CARD = CardDefinition("BGPurity", 0, (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 3, Target.SELF),
), exhaust=True, upgrade=UPGRADED)
