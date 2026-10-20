"""Physical boss relic deck from AbstractBGRelic.initializeBossRelics."""

from .rng import RNG


BOSS_RELIC_OFFER_SIZE = 3


# Source insertion order before its seeded shuffle; excluded Eternal Feather is
# commented out in the pinned mod.
BOARD_GAME_BOSS_RELIC_DECK: tuple[str, ...] = (
    "BGAstrolabe", "BGPandora's Box", "BGEmpty Cage", "BGOrrery",
    "BGCalling Bell", "BGEnchiridion", "BGBlack Blood", "BGHolyWater",
    "BGSnecko Eye", "BGCoffee Dripper", "BGFusion Hammer", "BGEctoplasm",
    "BGRing of the Serpent", "BGWristBlade", "BGCursed Key", "BGSozu",
    "BGMarkOfPain", "BGTiny House", "BGWhite Beast Statue", "BGFrozenCore",
)


def shuffled_boss_relic_deck(seed: int) -> tuple[str, ...]:
    """Create a reproducible permutation of the source's twenty boss relics."""
    deck = list(BOARD_GAME_BOSS_RELIC_DECK)
    RNG(seed).shuffle(deck)
    return tuple(deck)


def draw_boss_relic_key(deck: tuple[str, ...]) -> tuple[str, tuple[str, ...]]:
    """Preview the top boss relic and rotate it, matching the pinned source."""
    if not deck:
        raise ValueError("boss relic deck is empty")
    return deck[0], deck[1:] + deck[:1]
