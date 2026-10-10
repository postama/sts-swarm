"""Regret curse; source: cards/BGCurse/BGRegret.java."""

from ....definitions import CardDefinition, CardKind


CARD = CardDefinition("BGRegret", 0, (), playable=False, retain=True,
                      card_kind=CardKind.CURSE)
