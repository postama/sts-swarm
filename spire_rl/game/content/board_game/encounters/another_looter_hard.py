"""Another Looter (Hard); source: BoardGame.java addMonster registration.

The source changes screen positions; the hard Looter and Mugger gameplay is
the same pair as Looter (Hard).
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from .looter_hard import ENCOUNTER as LOOTER_HARD


ENCOUNTER = EncounterDefinition(
    "BoardGame:Another Looter (Hard)", LOOTER_HARD.enemies, LOOTER_HARD.rows,
    ENCOUNTER_REWARDS["BoardGame:Another Looter (Hard)"],
)
