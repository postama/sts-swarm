"""Three Darklings; source: BoardGame.java addMonster registration."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.darkling import make_darkling


ENCOUNTER = EncounterDefinition(
    "BoardGame:3 Darklings",
    (make_darkling("2S3"), make_darkling("32S"), make_darkling("S32")),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:3 Darklings"],
)
