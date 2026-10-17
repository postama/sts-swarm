"""Nemesis; source: BoardGame.java addMonster and BGNemesis.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.nemesis import make_nemesis


def make_nemesis_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Nemesis", (make_nemesis(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Nemesis"],
    )


ENCOUNTER = make_nemesis_encounter()
