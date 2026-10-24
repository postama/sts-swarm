"""Dazed status; source: cards/BGStatus/BGDazed.java."""

from ....definitions import CardDefinition, CardKind, CardTag

CARD = CardDefinition(
    "BGDazed", 0, (), playable=False, ethereal=True, purge_on_exhaust=True,
    card_kind=CardKind.STATUS,
    tags=(CardTag.BOARD_GAME_STATUS,),
)
