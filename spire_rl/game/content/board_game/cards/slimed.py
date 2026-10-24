"""Slimed status; source: cards/BGStatus/BGSlimed.java."""

from ....definitions import CardDefinition, CardKind, CardTag

CARD = CardDefinition("BGSlimed", 1, (), exhaust=True, purge_on_exhaust=True,
                      card_kind=CardKind.STATUS,
                      tags=(CardTag.BOARD_GAME_STATUS,))
