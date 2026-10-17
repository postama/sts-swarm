"""Slime Boss; source: BoardGame.java and BGSlimeBoss.java.

The source reward row uses the unprefixed key.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.slime_boss import make_slime_boss


def make_slime_boss_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:SlimeBoss", (make_slime_boss(ascension),), (0,),
        ENCOUNTER_REWARDS["Slime Boss"],
    )


ENCOUNTER = make_slime_boss_encounter()
