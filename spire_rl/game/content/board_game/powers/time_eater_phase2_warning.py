"""Time Eater's pending Haste phase; source: powers/BGTimeEaterPhase2WarningPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGTimeEaterPhase2WarningPower", (), max_stacks=1,
                        marks_first_defeat_revival=True)
