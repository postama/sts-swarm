"""Slime Trio; source: BoardGame.java addMonster registration.

The medium Acid and Spike Slimes each draw from their own persistent pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPIKE_SLIME_SMALL
from .acid_slime_pool import POOL as ACID_POOL
from .spike_slime_pool import POOL as SPIKE_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Slime Trio",
    (SPIKE_SLIME_SMALL, ACID_POOL.variants[0], SPIKE_POOL.variants[0]),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:Slime Trio"],
    (None, ACID_POOL, SPIKE_POOL),
)
