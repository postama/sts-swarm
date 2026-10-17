"""Awakened One; source: BoardGame.java addMonster registration.

The two Cultists use talk=false, which changes only audiovisual dialogue.
The mod's reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CULTIST
from ..enemies.awakened_one import make_awakened_one


def make_awakened_one_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Awakened One",
        (CULTIST, CULTIST, make_awakened_one(ascension)),
        (0, 0, 0),
        ENCOUNTER_REWARDS["Awakened One"],
    )


ENCOUNTER = make_awakened_one_encounter()
