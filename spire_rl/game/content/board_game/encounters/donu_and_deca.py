"""Donu and Deca; source: BoardGame.java addMonster registration.

The registered combat key has a BoardGame prefix; MonsterGroupRewardsList.java
uses the unprefixed key for this encounter's reward row.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.deca import make_deca
from ..enemies.donu import make_donu


def make_donu_and_deca(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Donu and Deca",
        (make_deca(ascension), make_donu(ascension)),
        (0, 0),
        ENCOUNTER_REWARDS["Donu and Deca"],
    )


ENCOUNTER = make_donu_and_deca()
