"""Automaton; source: BoardGame.java and BGBronzeAutomaton.java.

The source reward row is unprefixed, while the registered combat key is not.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.bronze_automaton import make_bronze_automaton


def make_automaton_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Automaton", (make_bronze_automaton(ascension),), (0,),
        ENCOUNTER_REWARDS["Automaton"],
    )


ENCOUNTER = make_automaton_encounter()
