"""Ascension 13's Act III boss sequence.

Source: official board-game rulebook v2.30, Ascension 13; pinned mod
patches/Ascension.java DoubleBossPatch.
"""

from dataclasses import dataclass

from .definitions import RunRegion


@dataclass(frozen=True, slots=True)
class DoubleBossRule:
    minimum_ascension: int
    region: RunRegion
    bosses_required: int
    different_bosses: bool = True


ASCENSION_DOUBLE_BOSS = DoubleBossRule(13, RunRegion.BEYOND, 2)
