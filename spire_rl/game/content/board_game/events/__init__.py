"""Source-verified board-game run events."""

from .beggar import EVENT as BEGGAR
from .back_to_basics import EVENT as BACK_TO_BASICS
from .golden_shrine import EVENT as GOLDEN_SHRINE
from .golden_wing import EVENT as GOLDEN_WING
from .transmogrifier import EVENT as TRANSMOGRIFIER

EVENTS = {event.key: event for event in (BACK_TO_BASICS, BEGGAR, GOLDEN_SHRINE,
                                        GOLDEN_WING, TRANSMOGRIFIER)}
