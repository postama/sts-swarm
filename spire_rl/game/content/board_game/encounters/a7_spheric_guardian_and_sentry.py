"""A7 Spheric Guardian and Sentry A; source: BoardGame.java addMonster.

The source pairs a Spheric Guardian with the D3 Sentry variant.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPHERIC_GUARDIAN
from ..enemies.sentry import make_sentry


ENCOUNTER = EncounterDefinition(
    "BoardGame:A7 Spheric Guardian and Sentry A",
    (SPHERIC_GUARDIAN, make_sentry("D3")), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:A7 Spheric Guardian and Sentry A"],
)
