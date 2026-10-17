"""Large Slime; source: BoardGame.java addMonster and BGAcidSlime_L.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.acid_slime_large import make_large_acid_slime


def make_large_slime_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Large Slime",
        (make_large_acid_slime(ascension=ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Large Slime"],
    )


ENCOUNTER = make_large_slime_encounter()
