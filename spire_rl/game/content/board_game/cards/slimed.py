"""Slimed status; source: cards/BGStatus/BGSlimed.java."""

from ....definitions import CardDefinition, CardKind

CARD = CardDefinition("BGSlimed", 1, (), exhaust=True, purge_on_exhaust=True,
                      card_kind=CardKind.STATUS)
