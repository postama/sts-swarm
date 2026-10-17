"""Two Louse; source: BoardGame.java addMonster registration.

The Red Louse has the fixed easy S21 pattern. The Green Louse draws from
BGExordium's two-pattern pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies import RED_LOUSE
from .green_louse_pool import POOL as GREEN_LOUSE_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:2 Louse", (RED_LOUSE, GREEN_LOUSE_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:2 Louse"],
    (None, GREEN_LOUSE_POOL),
)
