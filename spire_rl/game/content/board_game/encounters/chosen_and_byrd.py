"""Chosen and Byrd; source: BoardGame.java addMonster registration.

Chosen has 16 HP; Byrd draws from the shared City pattern pool.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.chosen import make_chosen
from .byrd_pool import POOL as BYRD_POOL


ENCOUNTER = EncounterDefinition(
    "BoardGame:Chosen and Byrd",
    (make_chosen(16), BYRD_POOL.variants[0]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Chosen and Byrd"],
    (None, BYRD_POOL),
)
