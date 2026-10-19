"""Act-key reward choices used by the board-game run."""

from dataclasses import dataclass

from .definitions import ActKey, Effect, EffectType, RoomKind, RunRegion, Target


SAPPHIRE_KEY_EFFECT = Effect(EffectType.GAIN_ACT_KEY, 1,
                             Target.SELF, act_key=ActKey.SAPPHIRE)


@dataclass(frozen=True, slots=True)
class SapphireKeyChoice:
    """Take a Sapphire Key instead of its linked relic reward."""

    room_kind: RoomKind
    reward: Effect = SAPPHIRE_KEY_EFFECT

    def __post_init__(self) -> None:
        if self.room_kind not in (RoomKind.ELITE, RoomKind.TREASURE):
            raise ValueError("Sapphire Key choice requires an elite or treasure reward")
        if self.reward != SAPPHIRE_KEY_EFFECT:
            raise ValueError("Sapphire Key choice requires the Sapphire gain effect")


SAPPHIRE_KEY_ELITE_CHOICE = SapphireKeyChoice(RoomKind.ELITE)
SAPPHIRE_KEY_TREASURE_CHOICE = SapphireKeyChoice(RoomKind.TREASURE)


@dataclass(frozen=True, slots=True)
class ActFourGate:
    """The keys required before entering the Ending through normal progression."""

    destination: RunRegion = RunRegion.ENDING
    required_keys: frozenset[ActKey] = frozenset(ActKey)

    def __post_init__(self) -> None:
        if (self.destination != RunRegion.ENDING
                or self.required_keys != frozenset(ActKey)):
            raise ValueError("Act IV gate requires the Ending and all three keys")


ACT_FOUR_GATE = ActFourGate()
