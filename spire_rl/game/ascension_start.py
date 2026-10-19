"""Source-defined card insertion during Exordium ascension setup."""

from dataclasses import dataclass

from .content.board_game.cards.ascenders_bane import CARD as ASCENDERS_BANE
from .definitions import CardDefinition


@dataclass(frozen=True, slots=True)
class AscensionStartingCard:
    minimum_ascension: int
    card: CardDefinition

    def __post_init__(self) -> None:
        if (type(self.minimum_ascension) is not int
                or not 0 <= self.minimum_ascension <= 20
                or not isinstance(self.card, CardDefinition)):
            raise ValueError("starting card needs an ascension threshold and card")


# Ascension259Patch.MaxHPPatch adds this directly to the top of the master deck.
ASCENDERS_BANE_START = AscensionStartingCard(5, ASCENDERS_BANE)
