"""Hallway Encounter; source: events/BGHallwayEncounter.java.

Outside the first Exordium event, it consumes the next normal encounter and
clears the room's reward list. On Exordium floor two it skips the encounter,
undoes Ssserpent Head's room-entry Gold, and grants the spent-event marker.
"""

from ....definitions import (EncounterRewardDefinition, EventDefinition,
                             EventOptionDefinition, RoomKind)
from ..relics import DISCARDED_HALLWAY_EVENT, SSSERPENT_HEAD


EVENT = EventDefinition("BGHallwayEncounter", (
    EventOptionDefinition(
        "fight", encounter_deck=RoomKind.COMBAT,
        combat_reward=EncounterRewardDefinition("Hallway Encounter")),
), first_exordium_floor_skip=True,
    first_exordium_skip_marker=DISCARDED_HALLWAY_EVENT,
    first_exordium_skip_refund_relic=SSSERPENT_HEAD,
    first_exordium_skip_refund_gold=2)
