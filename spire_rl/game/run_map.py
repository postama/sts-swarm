"""Deterministic room topology for run movement decisions."""

from dataclasses import dataclass

from .definitions import ActKey, Effect, EffectType, RoomKind, Target
from .content.board_game.cards.burn import CARD as BURN


# BGTheEnding.BurningEliteBuffPatch queues these after combat begins.
BURNING_ELITE_EFFECT = Effect(EffectType.ADD_TO_DRAW_RANDOM, 2,
                             Target.PLAYER, card=BURN)
EMERALD_KEY_REWARD_EFFECT = Effect(EffectType.GAIN_ACT_KEY, 1,
                                   Target.SELF, act_key=ActKey.EMERALD)


@dataclass(frozen=True, slots=True)
class MapRoom:
    key: str
    row: int
    kind: RoomKind
    burning_elite: bool = False

    def __post_init__(self) -> None:
        if not self.key or type(self.row) is not int or self.row < 0:
            raise ValueError("map room needs a key and nonnegative row")
        if not isinstance(self.kind, RoomKind):
            raise ValueError("map room needs a room kind")
        if type(self.burning_elite) is not bool or (self.burning_elite
                                                   and self.kind != RoomKind.ELITE):
            raise ValueError("burning elite marker requires an elite room")


@dataclass(frozen=True, slots=True)
class RunMap:
    rooms: tuple[MapRoom, ...]
    paths: tuple[tuple[str, str], ...]
    start: str

    def __post_init__(self) -> None:
        by_key = {room.key: room for room in self.rooms}
        if len(by_key) != len(self.rooms) or self.start not in by_key:
            raise ValueError("map needs distinct rooms and a valid start")
        if len(set(self.paths)) != len(self.paths):
            raise ValueError("map paths must be distinct")
        for origin, destination in self.paths:
            if (origin not in by_key or destination not in by_key
                    or by_key[destination].row != by_key[origin].row + 1):
                raise ValueError("map paths must climb exactly one row")

    def room(self, key: str) -> MapRoom:
        for room in self.rooms:
            if room.key == key:
                return room
        raise KeyError(key)

    def has_path(self, origin: str, destination: str) -> bool:
        return (origin, destination) in self.paths

    def has_exit_to_row(self, origin: str, row: int) -> bool:
        return any(source == origin and self.room(destination).row == row
                   for source, destination in self.paths)
