"""Immutable rules shared by the simulator and neural tensorization."""

from dataclasses import dataclass
from enum import IntEnum


class EffectType(IntEnum):
    DEAL_DAMAGE = 1
    GAIN_BLOCK = 2


class Target(IntEnum):
    SELF = 1
    ENEMY = 2


class Trigger(IntEnum):
    TURN_START = 1


class Resource(IntEnum):
    ENERGY = 1


@dataclass(frozen=True, slots=True)
class Effect:
    type: EffectType
    amount: int
    target: Target

    def __post_init__(self) -> None:
        if self.amount < 0:
            raise ValueError("effect amount must be nonnegative")


@dataclass(frozen=True, slots=True)
class TriggeredEffect:
    trigger: Trigger
    probability: float
    effects: tuple[Effect, ...]

    def __post_init__(self) -> None:
        if not 0 <= self.probability <= 1:
            raise ValueError("trigger probability must be in [0, 1]")


@dataclass(frozen=True, slots=True)
class CardDefinition:
    key: str
    cost: int
    effects: tuple[Effect, ...]

    def __post_init__(self) -> None:
        if self.cost < 0:
            raise ValueError("card cost must be nonnegative")


@dataclass(frozen=True, slots=True)
class RelicDefinition:
    key: str
    triggered_effects: tuple[TriggeredEffect, ...]


CARDS = {
    "strike": CardDefinition("strike", 1, (Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),)),
    "defend": CardDefinition("defend", 1, (Effect(EffectType.GAIN_BLOCK, 5, Target.SELF),)),
    "heavy_strike": CardDefinition("heavy_strike", 2, (Effect(EffectType.DEAL_DAMAGE, 14, Target.ENEMY),)),
}

LUCKY_SHIELD = RelicDefinition(
    "lucky_shield",
    (TriggeredEffect(Trigger.TURN_START, 1 / 6, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),)),),
)
