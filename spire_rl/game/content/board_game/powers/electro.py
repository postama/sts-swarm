"""Electrodynamics orb target power; source: powers/BGElectroPower.java.

The printed card selects one row for each Lightning hit. The pinned mod's
BGLightningOrbEvokeAction uses all-enemy damage while this power is active.
"""

from ....definitions import PowerDefinition
from ..orbs.lightning import ORB as LIGHTNING


POWER = PowerDefinition("BGElectroPower", (), max_stacks=1,
                        orb_damage_chosen_row=LIGHTNING)
