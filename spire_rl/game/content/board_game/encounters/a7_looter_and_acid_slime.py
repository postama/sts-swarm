"""A7 Looter and Acid Slime; source: BoardGame.java addMonster.

Looter uses its ascension HP variant; Acid Slime draws a medium pattern from
the shared BGExordium pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.looter import make_looter
from .acid_slime_pool import POOL as ACID_POOL


def make_a7_looter_and_acid_slime(ascension: int = 7) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:A7 Looter and Acid Slime",
        (make_looter(ascension), ACID_POOL.variants[0]), (0, 0),
        ENCOUNTER_REWARDS["BoardGame:A7 Looter and Acid Slime"],
        (None, ACID_POOL),
    )


ENCOUNTER = make_a7_looter_and_acid_slime()
