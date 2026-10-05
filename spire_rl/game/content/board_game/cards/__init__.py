"""Playable card definitions, added only after source and simulation checks."""

from ....definitions import CardDefinition
from .strike_red import CARD as STRIKE_RED

CARDS: dict[str, CardDefinition] = {STRIKE_RED.key: STRIKE_RED}
from .defend_watcher import CARD as DEFEND_WATCHER
CARDS[DEFEND_WATCHER.key] = DEFEND_WATCHER
from .defend_blue import CARD as DEFEND_BLUE
CARDS[DEFEND_BLUE.key] = DEFEND_BLUE
from .defend_green import CARD as DEFEND_GREEN
CARDS[DEFEND_GREEN.key] = DEFEND_GREEN
from .defend_red import CARD as DEFEND_RED
CARDS[DEFEND_RED.key] = DEFEND_RED
from .strike_watcher import CARD as STRIKE_WATCHER
CARDS[STRIKE_WATCHER.key] = STRIKE_WATCHER
from .strike_blue import CARD as STRIKE_BLUE
CARDS[STRIKE_BLUE.key] = STRIKE_BLUE
from .strike_green import CARD as STRIKE_GREEN
CARDS[STRIKE_GREEN.key] = STRIKE_GREEN
