from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class PlayCard:
    hand_index: int


@dataclass(frozen=True, slots=True)
class EndTurn:
    pass


@dataclass(frozen=True, slots=True)
class UsePotion:
    potion_index: int


Action = PlayCard | UsePotion | EndTurn
