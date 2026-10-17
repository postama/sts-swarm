"""Jaw Worms (Hard); source: BoardGame.java addMonster registration.

Three difficulty-2 Jaw Worms use the fixed SDA, DAS, and ASD sequences.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.jaw_worm import make_jaw_worm


ENCOUNTER = EncounterDefinition(
    "BoardGame:Jaw Worms (Hard)",
    (make_jaw_worm(2, "SDA"), make_jaw_worm(2, "DAS"),
     make_jaw_worm(2, "ASD")),
    (0, 0, 0),
    ENCOUNTER_REWARDS["BoardGame:Jaw Worms (Hard)"],
)
