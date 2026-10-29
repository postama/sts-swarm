"""Slow's Attack damage bonus; source: powers/BGSlowPower.java.

The printed localization limits the bonus to Attacks. The Java damage callback
also applies it to normal damage from Skills; this follows the printed rule.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGSlowPower", (), max_stacks=1,
                        incoming_normal_attack_damage_bonus_per_stack=1)
