"""Playable card definitions, added only after source and simulation checks."""

from ....definitions import CardDefinition
from .strike_red import CARD as STRIKE_RED

CARDS: dict[str, CardDefinition] = {STRIKE_RED.key: STRIKE_RED}
