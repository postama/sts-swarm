"""Playable orb definitions from the pinned board-game mod."""

from ....definitions import OrbDefinition
from .lightning import ORB as LIGHTNING

ORBS: dict[str, OrbDefinition] = {orb.key: orb for orb in (LIGHTNING,)}
