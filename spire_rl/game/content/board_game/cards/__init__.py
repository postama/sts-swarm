"""Playable card definitions, added only after source and simulation checks."""

from ....definitions import CardDefinition
from .strike_red import CARD as STRIKE_RED

CARDS: dict[str, CardDefinition] = {STRIKE_RED.key: STRIKE_RED}
from .strike_blue import CARD as STRIKE_BLUE
CARDS[STRIKE_BLUE.key] = STRIKE_BLUE
from .strike_green import CARD as STRIKE_GREEN
CARDS[STRIKE_GREEN.key] = STRIKE_GREEN
