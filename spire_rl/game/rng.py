"""Small explicit PRNG; its integer state can be copied or serialized."""

from dataclasses import dataclass
from typing import TypeVar

T = TypeVar("T")

MASK = (1 << 64) - 1


@dataclass(slots=True)
class RNG:
    state: int

    def __post_init__(self) -> None:
        self.state &= MASK

    def random(self) -> float:
        # SplitMix64, using the upper 53 bits for an IEEE double in [0, 1).
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        return ((z ^ (z >> 31)) >> 11) / (1 << 53)

    def shuffle(self, items: list[T]) -> None:
        for i in range(len(items) - 1, 0, -1):
            j = int(self.random() * (i + 1))
            items[i], items[j] = items[j], items[i]
