"""Source-verified board-game run events."""

from .beggar import EVENT as BEGGAR
from .back_to_basics import EVENT as BACK_TO_BASICS
from .augmenter import EVENT as AUGMENTER
from .cleric import EVENT as CLERIC
from .golden_shrine import EVENT as GOLDEN_SHRINE
from .golden_wing import EVENT as GOLDEN_WING
from .living_wall import EVENT as LIVING_WALL
from .purification_shrine import EVENT as PURIFICATION_SHRINE
from .secret_portal import EVENT as SECRET_PORTAL
from .transmogrifier import EVENT as TRANSMOGRIFIER
from .upgrade_shrine import EVENT as UPGRADE_SHRINE

EVENTS = {event.key: event for event in (AUGMENTER, BACK_TO_BASICS, BEGGAR, CLERIC, GOLDEN_SHRINE,
                                        GOLDEN_WING, LIVING_WALL, PURIFICATION_SHRINE, SECRET_PORTAL, TRANSMOGRIFIER,
                                        UPGRADE_SHRINE)}
