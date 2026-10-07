"""Playable orb definitions from the pinned board-game mod."""

from ....definitions import OrbDefinition
from .dark import ORB as DARK
from .frost import ORB as FROST
from .lightning import ORB as LIGHTNING

ORBS: dict[str, OrbDefinition] = {orb.key: orb for orb in (DARK, FROST, LIGHTNING)}
