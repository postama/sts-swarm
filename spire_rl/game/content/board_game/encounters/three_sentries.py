"""Three Sentries; source: BoardGame.java addMonster registration.

The third 2D Sentry changes at ascensions 1 and 12.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.sentry import make_sentry


def make_three_sentries(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:3 Sentries",
        (make_sentry("3D", ascension), make_sentry("D3", ascension),
         make_sentry("2D", ascension)),
        (0, 0, 0),
        ENCOUNTER_REWARDS["BoardGame:3 Sentries"],
    )


ENCOUNTER = make_three_sentries()
