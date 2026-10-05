from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class PlayCard:
    hand_index: int


@dataclass(frozen=True, slots=True)
class EndTurn:
    pass


Action = PlayCard | EndTurn
