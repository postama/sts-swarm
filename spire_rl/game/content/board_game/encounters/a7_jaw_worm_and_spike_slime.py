"""A7 Jaw Worm and Spike Slime; source: BoardGame.java addMonster.

Jaw Worm uses difficulty 3; medium Spike Slime draws from BGExordium's pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.jaw_worm import make_jaw_worm
from .spike_slime_pool import POOL as SPIKE_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:A7 Jaw Worm and Spike Slime",
    (make_jaw_worm(3), SPIKE_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:A7 Jaw Worm and Spike Slime"],
    (None, SPIKE_POOL),
)
