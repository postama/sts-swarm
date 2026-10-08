"""Scrawl and upgrade; source: cards/BGPurple/BGScrawl.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


_EFFECTS = (Effect(EffectType.DRAW_CARDS, 5, Target.SELF),)

UPGRADED = CardDefinition("BGScrawl+", 0, _EFFECTS, exhaust=True)
CARD = CardDefinition("BGScrawl", 1, _EFFECTS, exhaust=True,
                      upgrade=UPGRADED)
