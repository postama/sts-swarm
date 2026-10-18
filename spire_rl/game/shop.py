"""Board-game merchant card stock and prices from BGMerchant/AbstractBGCard."""

from dataclasses import dataclass

from .definitions import CardRarity
from .normal_reward_deck import COMMON_CARDS, UNCOMMON_CARDS
from .rare_reward_deck import RARE_CARDS
from .colorless_reward_deck import COLORLESS_REWARD_CARDS


_CARD_PRICES = {
    CardRarity.COMMON: 2,
    CardRarity.UNCOMMON: 3,
    CardRarity.RARE: 6,
}


_COMMON = {key for pool in COMMON_CARDS.values() for key in pool} | {"BGClaw2"}
_UNCOMMON = {key for pool in UNCOMMON_CARDS.values() for key in pool}
_RARE = {key for pool in RARE_CARDS.values() for key in pool}
_COLORLESS_RARE = {
    "BGApotheosis", "BGHandOfGreed", "BGMaster of Strategy",
    "BGMayhem", "BGThe Bomb",
}


def shop_card_price(card_key: str, *, colorless: bool) -> int:
    """AbstractBGCard.getPrice, using the pinned physical-pool rarities."""
    if colorless:
        if card_key not in COLORLESS_REWARD_CARDS:
            raise ValueError("shop colorless card is absent from its source pool")
        rarity = (CardRarity.RARE if card_key in _COLORLESS_RARE
                  else CardRarity.UNCOMMON)
    else:
        rarity = (CardRarity.COMMON if card_key in _COMMON else
                  CardRarity.UNCOMMON if card_key in _UNCOMMON else
                  CardRarity.RARE if card_key in _RARE else None)
        if rarity is None:
            raise ValueError("shop colored card is absent from its source pool")
    return _CARD_PRICES[rarity]


@dataclass(frozen=True, slots=True)
class ShopCardOffer:
    card_key: str
    price: int
    colorless: bool

    def __post_init__(self) -> None:
        if (not self.card_key or type(self.price) is not int or self.price < 0
                or type(self.colorless) is not bool):
            raise ValueError("shop card offer needs a card, price, and color pool")


@dataclass(frozen=True, slots=True)
class ShopRelicOffer:
    relic_key: str
    price: int

    def __post_init__(self) -> None:
        if not self.relic_key or type(self.price) is not int or self.price < 0:
            raise ValueError("shop relic offer needs a relic and price")


@dataclass(frozen=True, slots=True)
class ShopPotionOffer:
    potion_key: str
    price: int

    def __post_init__(self) -> None:
        if not self.potion_key or type(self.price) is not int or self.price < 0:
            raise ValueError("shop potion offer needs a potion and price")
