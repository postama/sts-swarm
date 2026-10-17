"""A7 Shelled Parasite and Fungi Beast; source: BoardGame.java addMonster.

The summoned s2! Fungi Beast has 6 HP and weaker Strength growth.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.fungi_beast import make_fungi_beast
from ..enemies.shelled_parasite import make_shelled_parasite


ENCOUNTER = EncounterDefinition(
    "BoardGame:A7 Shelled Parasite and Fungi Beast",
    (make_shelled_parasite(7), make_fungi_beast("s2!", summoned=True)),
    (0, 0),
    ENCOUNTER_REWARDS["BoardGame:A7 Shelled Parasite and Fungi Beast"],
)
