"""Cultist and Spike Slime; source: BoardGame.java addMonster registration.

The medium Spike Slime draws a pattern from BGExordium's persistent pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import CULTIST
from .spike_slime_pool import POOL as SPIKE_SLIME_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Cultist and SpikeSlime",
    (CULTIST, SPIKE_SLIME_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Cultist and SpikeSlime"],
    (None, SPIKE_SLIME_POOL),
)
