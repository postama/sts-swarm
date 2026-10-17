"""Reptomancer; source: BoardGame.java addMonster and BGReptomancer.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.reptomancer import make_reptomancer


def make_reptomancer_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Reptomancer", (make_reptomancer(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Reptomancer"],
    )


ENCOUNTER = make_reptomancer_encounter()
