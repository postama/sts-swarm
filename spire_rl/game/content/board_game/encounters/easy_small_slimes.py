"""Easy Small Slimes; source: BoardGame.java addMonster registration.

The small Spike Slime is fixed; the medium Acid Slime draws one pattern from
BGExordium's persistent four-pattern pool when combat starts.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import SPIKE_SLIME_SMALL
from .acid_slime_pool import POOL as ACID_SLIME_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Easy Small Slimes",
    (SPIKE_SLIME_SMALL, ACID_SLIME_POOL.variants[0]),
    (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Easy Small Slimes"],
    (None, ACID_SLIME_POOL),
)
