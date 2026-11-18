"""Board-game merchant card stock and prices from BGMerchant/AbstractBGCard."""

from dataclasses import dataclass

from .definitions import CardDefinition, CardRarity


_CARD_PRICES = {
    CardRarity.COMMON: 2,
    CardRarity.UNCOMMON: 3,
    CardRarity.RARE: 6,
}


def shop_card_price(card: CardDefinition) -> int:
    """AbstractBGCard.getPrice from the card's structured source rarity."""
    if card.rarity is None:
        raise ValueError("shop card needs a source rarity")
    return _CARD_PRICES.get(card.rarity, 9999)


@dataclass(frozen=True, slots=True)
class ShopCardOffer:
    card_key: str
    price: int
    colorless: bool
    preview_card_key: str | None = None
    from_rare: bool | None = None

    def __post_init__(self) -> None:
        if (not self.card_key or type(self.price) is not int or self.price < 0
                or type(self.colorless) is not bool
                or (self.from_rare is not None and type(self.from_rare) is not bool)
                or (self.colorless and self.from_rare)
                or (self.preview_card_key is not None and not self.preview_card_key)):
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
