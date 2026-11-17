"""Physical board-game Event card pools by Act."""

from .definitions import RunRegion
from .rng import RNG
from .content.board_game import events as event

# The pinned BoardGame.java event registrations give the Act membership. The
# rulebook v2.30 component list gives 12/14/11 base cards, 6/5/2 Ascension
# cards, and one unlock card. The mod registers Hallway twice in Act III; the
# physical count permits only one there. A reported physical unlock-C card
# identifies Sensory Stone as the Act III unlock. The Hallway multiplicity is
# therefore an inference from the count, rather than directly verified artwork.
# https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf
# https://boardgamegeek.com/thread/3636665/missing-c-events
BASE_EVENTS = {
    RunRegion.EXORDIUM: (event.LIVING_WALL.key, event.THE_LIBRARY.key,
                         event.GOLDEN_IDOL.key, event.GOLDEN_WING.key,
                         event.BONFIRE.key, event.TRANSMOGRIFIER.key,
                         event.CLERIC.key, event.UPGRADE_SHRINE.key,
                         event.GREMLIN_WHEEL.key, event.ACCURSED_BLACKSMITH.key,
                         event.LAB.key, event.BIG_FISH.key),
    RunRegion.CITY: (event.GREMLIN_WHEEL.key, event.GOLDEN_SHRINE.key,
                     event.CURSED_TOME.key, event.BACK_TO_BASICS.key,
                     event.AUGMENTER.key, event.DESIGNER.key,
                     event.WOMAN_IN_BLUE.key, event.BEGGAR.key,
                     event.KNOWING_SKULL.key, event.NOTE_FOR_YOURSELF.key,
                     event.COLOSSEUM.key, event.NLOTH.key,
                     event.WE_MEET_AGAIN.key, event.THE_JOUST.key),
    RunRegion.BEYOND: (event.GREMLIN_WHEEL.key, event.BONFIRE.key,
                       event.PURIFICATION_SHRINE.key, event.MIND_BLOOM.key,
                       event.TOMB_RED_MASK.key, event.FALLING.key,
                       event.SECRET_PORTAL.key, event.WINDING_HALLS.key,
                       event.NOTE_FOR_YOURSELF.key, event.THE_MOAI_HEAD.key,
                       event.FACE_TRADER.key),
}

ASCENSION_3_EVENTS = {
    RunRegion.EXORDIUM: (event.SCRAP_OOZE.key, event.WORLD_OF_GOOP.key,
                         event.DEAD_ADVENTURER.key,
                         event.HALLWAY_ENCOUNTER.key,
                         event.HALLWAY_ENCOUNTER.key,
                         event.MERCHANT_ENCOUNTER.key),
    RunRegion.CITY: (event.THE_MAUSOLEUM.key, event.FORGOTTEN_ALTAR.key,
                     event.HALLWAY_ENCOUNTER.key,
                     event.HALLWAY_ENCOUNTER.key,
                     event.MERCHANT_ENCOUNTER.key),
    RunRegion.BEYOND: (event.HALLWAY_ENCOUNTER.key,
                       event.MERCHANT_ENCOUNTER.key),
}


def event_pool(region: RunRegion, ascension: int, *,
               colorless_unlocked: bool = False) -> tuple[str, ...]:
    if not isinstance(region, RunRegion) or type(ascension) is not int or not 0 <= ascension <= 20:
        raise ValueError("invalid Event Act or Ascension")
    if type(colorless_unlocked) is not bool:
        raise ValueError("colorless unlock must be a boolean")
    cards = BASE_EVENTS.get(region, ())
    if ascension >= 3:
        cards += ASCENSION_3_EVENTS.get(region, ())
    if region == RunRegion.BEYOND and colorless_unlocked:
        cards += (event.SENSORY_STONE.key,)
    return cards


def shuffled_event_deck(region: RunRegion, ascension: int, rng: RNG, *,
                        colorless_unlocked: bool = False) -> tuple[str, ...]:
    cards = list(event_pool(region, ascension,
                            colorless_unlocked=colorless_unlocked))
    rng.shuffle(cards)
    return tuple(cards)
