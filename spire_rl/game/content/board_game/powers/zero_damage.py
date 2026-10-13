"""Temporary damage suppression; source: powers/BGZeroDamagePower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BoardGame:BGZeroDamagePower", (), max_stacks=1,
                        zero_non_hp_loss_damage=True,
                        expires_after_end_turn=True)
