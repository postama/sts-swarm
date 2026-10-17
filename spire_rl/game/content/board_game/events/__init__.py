"""Source-verified board-game run events."""

from .beggar import EVENT as BEGGAR
from .golden_shrine import EVENT as GOLDEN_SHRINE
from .golden_wing import EVENT as GOLDEN_WING
from .transmogrifier import EVENT as TRANSMOGRIFIER

EVENTS = {event.key: event for event in (BEGGAR, GOLDEN_SHRINE,
                                        GOLDEN_WING, TRANSMOGRIFIER)}
