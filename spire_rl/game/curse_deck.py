"""Physical board-game Curse reward deck from AbstractBGDungeon.java."""

from .rng import RNG


BOARD_GAME_CURSE_DECK: tuple[str, ...] = (
    "BGInjury", "BGInjury", "BGClumsy", "BGClumsy",
    "BGParasite", "BGParasite", "BGRegret", "BGRegret",
    "BGWrithe", "BGDoubt", "BGPain", "BGShame", "BGDecay",
)


def shuffled_curse_deck(seed: int) -> tuple[str, ...]:
    deck = list(BOARD_GAME_CURSE_DECK)
    RNG(seed).shuffle(deck)
    return tuple(deck)


def draw_curse_keys(deck: tuple[str, ...], count: int) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """Draw physical Curse copies without replacement."""
    if type(count) is not int or count < 0 or count > len(deck):
        raise ValueError("not enough Curses in the reward deck")
    return deck[:count], deck[count:]
