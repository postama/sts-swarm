"""Darkling Regrow; source: powers/BGRegrowPower.java and BGDarkling.java.

The power marks a Darkling for four-HP revival at round end when another
Darkling remains alive. The source removes and reapplies it around revival.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGRegrowPower", (), revive_if_group_survives_hp=4)
