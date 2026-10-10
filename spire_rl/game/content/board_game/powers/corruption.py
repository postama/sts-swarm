"""Corruption; source: powers/BGCorruptionPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGCorruptionPower", (), max_stacks=1,
                        free_skills=True, exhaust_skills_on_play=True)
