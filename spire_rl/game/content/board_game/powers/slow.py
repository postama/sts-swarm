"""Slow's Attack damage bonus; source: powers/BGSlowPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGSlowPower", (), max_stacks=1,
                        incoming_normal_attack_damage_bonus_per_stack=1)
