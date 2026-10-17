"""Lagavulin; source: BoardGame.java addMonster and BGLagavulin.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.lagavulin import make_lagavulin


def make_lagavulin_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Lagavulin", (make_lagavulin(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Lagavulin"],
    )


ENCOUNTER = make_lagavulin_encounter()
