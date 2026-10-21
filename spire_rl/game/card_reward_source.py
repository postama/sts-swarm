"""Physical deck provenance for a revealed card reward."""

from dataclasses import dataclass

from .definitions import BoardGameClass


@dataclass(frozen=True, slots=True)
class CardRewardSource:
    character: BoardGameClass | None  # None is the colorless rewards deck.
    rare: bool = False

    def __post_init__(self) -> None:
        if self.character is not None and not isinstance(self.character, BoardGameClass):
            raise ValueError("card reward source needs a character or colorless deck")
        if type(self.rare) is not bool or (self.character is None and self.rare):
            raise ValueError("colorless rewards have no rare deck")
