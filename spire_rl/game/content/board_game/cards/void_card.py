"""Void status (named Slimed); source: cards/BGStatus/BGVoidCard.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


CARD = CardDefinition(
    "BGVoidCard", 1, (), exhaust=True, purge_on_exhaust=True,
    on_draw_effects=(Effect(EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY, 1, Target.SELF),),
)
