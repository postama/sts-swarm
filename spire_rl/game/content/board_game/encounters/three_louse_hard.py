"""Three Louse (Hard); source: BoardGame.java addMonster registration.

The two Red Louse use fixed S22 and 21S patterns. The middle Green Louse
draws from the shared BGExordium pattern pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.red_louse import EASY_21S, HARD_S22
from .green_louse_pool import POOL as GREEN_LOUSE_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:3 Louse (Hard)",
    (HARD_S22, GREEN_LOUSE_POOL.variants[0], EASY_21S),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:3 Louse (Hard)"],
    (None, GREEN_LOUSE_POOL, None),
)
