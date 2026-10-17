"""Easy Jaw Worm; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.jaw_worm import make_jaw_worm


ENCOUNTER = EncounterDefinition(
    "BoardGame:Jaw Worm (Easy)", (make_jaw_worm(0),), (0,),
    ENCOUNTER_REWARDS["BoardGame:Jaw Worm (Easy)"],
)
