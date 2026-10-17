"""Physical colorless reward deck from AbstractBGDungeon and BGColorless.

The board-game source adds non-Basic, non-Special colorless cards once each,
then rotates previews to the bottom. A claimed card leaves the deck.
"""

from .rng import RNG


COLORLESS_REWARD_CARDS = (
    "BGApotheosis", "BGBlind", "BGDarkShackles", "BGDramatic Entrance",
    "BGFinesse", "BGFlash of Steel", "BGGhostly", "BGGood Instincts",
    "BGHandOfGreed", "BGImpatience", "BGMadness", "BGMaster of Strategy",
    "BGMayhem", "BGMind Blast", "BGPanacea", "BGPanache", "BGPurity",
    "BGSadistic Nature", "BGSwift Strike", "BGThe Bomb", "BGThinking Ahead",
    "BGTrip",
)


def shuffled_colorless_reward_deck(seed: int) -> tuple[str, ...]:
    cards = list(COLORLESS_REWARD_CARDS)
    RNG(seed).shuffle(cards)
    return tuple(cards)


def draw_colorless_offer(deck: tuple[str, ...], count: int = 3) -> tuple[tuple[str, ...], tuple[str, ...]]:
    if type(count) is not int or count <= 0 or not deck:
        raise ValueError("colorless reward draw needs a positive count and nonempty deck")
    offer = []
    for _ in range(count):
        key = deck[0]
        deck = deck[1:] + deck[:1]
        offer.append(key)
    return tuple(offer), deck


def remove_colorless_reward_copy(deck: tuple[str, ...], key: str) -> tuple[str, ...]:
    try:
        index = deck.index(key)
    except ValueError as error:
        raise ValueError("card is not in the colorless reward deck") from error
    return deck[:index] + deck[index + 1:]
