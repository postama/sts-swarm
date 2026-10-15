"""Board-game potion draw deck, separate from the combat random stream."""

from .rng import RNG
from .definitions import PotionDefinition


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


# PotionHelperPatch uses this lookup label, but BGWeakenPotion's runtime ID
# (and therefore its playable definition key) is BGWeak_Potion.
POTION_DRAW_ID: dict[str, str] = {"BGWeak Potion": "BGWeak_Potion"}


def potion_from_draw_key(catalog: dict[str, PotionDefinition], key: str) -> PotionDefinition:
    return catalog[POTION_DRAW_ID.get(key, key)]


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
