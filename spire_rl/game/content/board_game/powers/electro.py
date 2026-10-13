"""Electrodynamics orb target power; source: powers/BGElectroPower.java."""

from ....definitions import PowerDefinition
from ..orbs.lightning import ORB as LIGHTNING


POWER = PowerDefinition("BGElectroPower", (), max_stacks=1,
                        orb_damage_all_enemies=LIGHTNING)
