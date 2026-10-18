"""Colosseum; source: events/BGColosseum.java.

The mod draws one physical normal or elite encounter. Its event reward is
zero Gold for a standard fight or one relic requested with Rare tier for an
elite fight. AbstractBGRelic.returnRandomRelicPatch routes every non-boss
tier through the same physical relic deck, including this Rare request.
"""

from ....definitions import (EncounterRewardDefinition, EventDefinition,
                             EventOptionDefinition, RoomKind)


_NORMAL_REWARD = EncounterRewardDefinition("Colosseum Warm Up")
_ELITE_REWARD = EncounterRewardDefinition("Colosseum Main Event", relic=True)

EVENT = EventDefinition("BGColosseum", (
    EventOptionDefinition("continue", next_stage="fight"),
    EventOptionDefinition("warm_up", stage="fight",
                          encounter_deck=RoomKind.COMBAT,
                          combat_reward=_NORMAL_REWARD),
    EventOptionDefinition("main_event", stage="fight",
                          encounter_deck=RoomKind.ELITE,
                          combat_reward=_ELITE_REWARD),
))
