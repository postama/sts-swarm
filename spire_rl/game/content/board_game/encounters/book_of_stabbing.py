"""Book of Stabbing; source: BoardGame.java addMonster and BGBookOfStabbing.java."""

from ....definitions import EncounterDefinition
from ..encounter_rewards import ENCOUNTER_REWARDS
from ..enemies.book_of_stabbing import make_book_of_stabbing


def make_book_of_stabbing_encounter(ascension: int = 0) -> EncounterDefinition:
    return EncounterDefinition(
        "BoardGame:Book of Stabbing",
        (make_book_of_stabbing(ascension),), (0,),
        ENCOUNTER_REWARDS["BoardGame:Book of Stabbing"],
    )


ENCOUNTER = make_book_of_stabbing_encounter()
