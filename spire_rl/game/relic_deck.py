"""Shared physical relic draw deck from AbstractBGRelic.java at the pinned source."""

from .rng import RNG


# Source initialize() order, before its seeded shuffle. All non-boss tiers share it.
BOARD_GAME_RELIC_DECK: tuple[str, ...] = (
    "BGAkabeko", "BGAnchor", "BGBag of Preparation", "BGBird Faced Urn",
    "BGBlood Vial", "BGBlue Candle", "BGCalipers", "BGCaptainsWheel",
    "BGCentennialPuzzle", "BGCharonsAshes", "BGDead Branch", "BGDollysMirror",
    "BGDuality", "BGDu-Vu Doll", "BGGambling Chip", "BGGoldenEye",
    "BGGolden Idol", "BGGremlin Horn", "BGHappy Flower", "BGHornCleat",
    "BGIce Cream", "BGIncense Burner", "BGInkBottle", "BGLantern",
    "BGMeat on the Bone", "BGMercury Hourglass", "BGMolten Egg 2",
    "BGMummified Hand", "BGMutagenicStrength", "BGNecronomicon",
    "BGNilry's Codex", "BGNinjaScroll", "BGOddly Smooth Stone",
    "BGOld Coin", "BGOmamori", "BGOrichalcum", "BGPeace Pipe",
    "BGPen Nib", "BGPocketwatch", "BGRedMask", "BGRed Skull",
    "BGRegal Pillow", "BGRunic Pyramid", "BGSelf Forming Clay",
    "BGStoneCalendar", "BGStrikeDummy", "BGSsserpentHead",
    "BGSundial", "BGTheBoot", "BGTheAbacus", "BGTheCourier",
    "BGToolbox", "BGToxic Egg 2", "BGTungstenRod", "BGVajra",
    "BGWar Paint", "BGWhetstone", "BGWingedGreaves",
)


def shuffled_relic_deck(seed: int) -> tuple[str, ...]:
    """Create a reproducible permutation of the mod's 58 relic copies."""
    deck = list(BOARD_GAME_RELIC_DECK)
    RNG(seed).shuffle(deck)
    return tuple(deck)


def draw_relic_key(deck: tuple[str, ...]) -> tuple[str, tuple[str, ...]]:
    """Draw the top relic and recycle it to the bottom, matching source behavior."""
    if not deck:
        raise ValueError("relic deck is empty")
    return deck[0], deck[1:] + deck[:1]


def remove_relic_copy(deck: tuple[str, ...], key: str) -> tuple[str, ...]:
    """Discard one physical relic after acquisition or a printed redraw."""
    try:
        index = deck.index(key)
    except ValueError as error:
        raise ValueError("relic is not in the reward deck") from error
    return deck[:index] + deck[index + 1:]
