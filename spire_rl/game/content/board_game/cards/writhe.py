"""Writhe curse; source: cards/BGCurse/BGWrithe.java."""

from ....definitions import CardDefinition, CardKind


CARD = CardDefinition("BGWrithe", 1, (), exhaust=True,
                      card_kind=CardKind.CURSE)
