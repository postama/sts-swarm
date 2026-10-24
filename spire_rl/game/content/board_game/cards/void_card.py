"""Void status (named Slimed); source: cards/BGStatus/BGVoidCard.java."""

from ....definitions import CardDefinition, CardKind, CardTag, Effect, EffectType, Target


CARD = CardDefinition(
    "BGVoidCard", 1, (), exhaust=True, purge_on_exhaust=True,
    card_kind=CardKind.STATUS,
    tags=(CardTag.BOARD_GAME_STATUS,),
    on_draw_effects=(Effect(EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY, 1, Target.SELF),),
)
