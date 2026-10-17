"""Source-verified board-game run events."""

from .golden_shrine import EVENT as GOLDEN_SHRINE
from .golden_wing import EVENT as GOLDEN_WING

EVENTS = {event.key: event for event in (GOLDEN_SHRINE, GOLDEN_WING)}
