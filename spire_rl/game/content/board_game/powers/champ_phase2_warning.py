"""Champ phase warning; source: powers/BGChampPhase2WarningPower.java.

The source power has no active hook. It marks the scripted first-defeat revival
until Champ enters phase two.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGChampPhase2WarningPower", (), max_stacks=1,
                        marks_first_defeat_revival=True)
