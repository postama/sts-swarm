"""Board-game potion draw deck, separate from the combat random stream."""

from .rng import RNG


# Physical copies, in the order listed by PotionHelperPatch at the pinned source.
BOARD_GAME_POTION_DECK: tuple[str, ...] = (
    "BGBlock Potion", "BGEnergy Potion", "BGExplosive Potion", "BGFire Potion",
    "BGSwift Potion", "BGWeak Potion", "BGFearPotion", "BGSteroidPotion",
    "BGGamblersBrew", "BGBloodPotion", "BGGhostInAJar", "BGDistilledChaos",
    "BGEntropicBrew", "BGFairyPotion", "BGAttackPotion", "BGSkillPotion",
    "BGAncientPotion", "BGBlock Potion", "BGEnergy Potion",
    "BGExplosive Potion", "BGFire Potion", "BGSwift Potion", "BGWeak Potion",
    "BGFearPotion", "BGSteroidPotion", "BGLiquidMemories", "BGSneckoOil",
    "BGElixirPotion", "BGCunningPotion",
)


def shuffled_potion_deck(seed: int) -> tuple[str, ...]:
    """Create a reproducible permutation of the 29 physical potion copies."""
    deck = list(BOARD_GAME_POTION_DECK)
    RNG(seed).shuffle(deck)
    return tuple(deck)


def draw_potion_key(deck: tuple[str, ...]) -> tuple[str, tuple[str, ...]]:
    """Draw the top copy and recycle it to the bottom, as the mod currently does."""
    if not deck:
        raise ValueError("potion deck is empty")
    return deck[0], deck[1:] + deck[:1]
