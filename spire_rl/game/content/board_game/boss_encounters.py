"""Ascension-aware boss groups from AbstractBGDungeon.getEncounterPatch."""

from collections.abc import Callable

from ...definitions import EncounterDefinition
from .encounters.automaton import make_automaton_encounter
from .encounters.awakened_one import make_awakened_one_encounter
from .encounters.champ import make_champ_encounter
from .encounters.collector import make_collector_encounter
from .encounters.donu_and_deca import make_donu_and_deca
from .encounters.hexaghost import make_hexaghost_encounter
from .encounters.slime_boss import make_slime_boss_encounter
from .encounters.the_guardian import make_guardian_encounter
from .encounters.the_heart import make_heart_encounter
from .encounters.time_eater import make_time_eater_encounter


BOSS_FACTORIES: dict[str, Callable[[int], EncounterDefinition]] = {
    "BoardGame:TheGuardian": make_guardian_encounter,
    "BoardGame:Hexaghost": make_hexaghost_encounter,
    "BoardGame:SlimeBoss": make_slime_boss_encounter,
    "BoardGame:Automaton": make_automaton_encounter,
    "BoardGame:Collector": make_collector_encounter,
    "BoardGame:Champ": make_champ_encounter,
    "BoardGame:Awakened One": make_awakened_one_encounter,
    "BoardGame:Time Eater": make_time_eater_encounter,
    "BoardGame:Donu and Deca": make_donu_and_deca,
    "BoardGame:The Heart": make_heart_encounter,
}
