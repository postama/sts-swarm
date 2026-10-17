"""Fungi Beasts; source: BoardGame.java addMonster registration.

The first beast follows 21S and the second S21; both are the normal,
unsummoned variants with Spore Cloud.
"""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.fungi_beast import VARIANTS


ENCOUNTER = EncounterDefinition(
    "BoardGame:Fungi Beasts", (VARIANTS[0], VARIANTS[1]), (0, 0),
    ENCOUNTER_REWARDS["BoardGame:Fungi Beasts"],
)
