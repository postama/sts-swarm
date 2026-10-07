"""Playable power definitions from the pinned board-game mod."""

from ....definitions import PowerDefinition
from .orb_end_of_turn import POWER as ORB_END_OF_TURN
from .orb_evoke import POWER as ORB_EVOKE
from .static_discharge import POWER as STATIC_DISCHARGE

POWERS: dict[str, PowerDefinition] = {
    power.key: power for power in (ORB_END_OF_TURN, ORB_EVOKE, STATIC_DISCHARGE)
}
