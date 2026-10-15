"""Physical character rare-card decks from AbstractBGDungeon.java.

Each character's card pool contributes one copy of every Rare to its own
shuffled deck. A draw rotates the copy to the bottom; claiming a reward removes
that copy from the deck separately.
"""

from .definitions import BoardGameClass
from .rng import RNG


RARE_CARDS: dict[BoardGameClass, tuple[str, ...]] = {
    BoardGameClass.IRONCLAD: (
        "BGExhume", "BGBerserk", "BGDouble Tap", "BGUppercut",
        "BGFiend Fire", "BGBludgeon", "BGImmolate", "BGBarricade",
        "BGLimit Break", "BGImpervious", "BGOffering", "BGCorruption",
        "BGFeed", "BGDemon Form", "BGJuggernaut",
    ),
    BoardGameClass.SILENT: (
        "BGStormOfSteel", "BGAdrenaline", "BGDoppelganger",
        "BGGrandFinale", "BGBulletTime", "BGEnvenom", "BGUnload",
        "BGAfterImage", "BGBurst", "BGAThousandCuts", "BGDieDieDie",
        "BGToolsOfTheTrade", "BGCorpseExplosion", "BGWraithForm",
        "BGMalaise",
    ),
    BoardGameClass.DEFECT: (
        "BGAmplify", "BGSeek", "BGMeteorStrike", "BGElectrodynamics",
        "BGBuffer", "BGStaticDischarge", "BGThunderStrike", "BGEchoForm",
        "BGFission", "BGHyperbeam", "BGMultiCast", "BGAllForOne",
        "BGDefragment", "BGCoreSurge", "BGRainbow",
    ),
    BoardGameClass.WATCHER: (
        "BGBrilliance", "BGRagnarok", "BGOmniscience", "BGDevotion",
        "BGBlasphemy", "BGScrawl", "BGVault", "BGConjureBlade",
        "BGWish", "BGJudgment", "BGDeusExMachina", "BGOmega",
        "BGEstablishment", "BGDevaForm", "BGSpiritShield",
    ),
}


def shuffled_rare_reward_deck(character: BoardGameClass, seed: int) -> tuple[str, ...]:
    if not isinstance(character, BoardGameClass):
        raise ValueError("rare reward deck needs a board-game character")
    cards = list(RARE_CARDS[character])
    RNG(seed).shuffle(cards)
    return tuple(cards)


def draw_rare_offer(deck: tuple[str, ...], count: int) -> tuple[tuple[str, ...], tuple[str, ...]]:
    """Draw count times, cycling the deck and showing each distinct card once."""
    if type(count) is not int or count <= 0 or not deck:
        raise ValueError("rare reward draw needs a positive count and nonempty deck")
    rotated = deck
    offer: list[str] = []
    for _ in range(count):
        key = rotated[0]
        rotated = rotated[1:] + rotated[:1]
        if key not in offer:
            offer.append(key)
    return tuple(offer), rotated


def remove_rare_reward_copy(deck: tuple[str, ...], key: str) -> tuple[str, ...]:
    """Remove one claimed physical copy, as removeCardFromRewardDeck does."""
    try:
        index = deck.index(key)
    except ValueError as error:
        raise ValueError("card is not in the rare reward deck") from error
    return deck[:index] + deck[index + 1:]
