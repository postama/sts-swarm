"""Snecko's next-card Energy threshold. Source: powers/BGConfusionPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGConfusion", (), min_stacks=-1, max_stacks=3,
                        replace_stacks_on_apply=True,
                        next_card_energy_cost_per_stack=1,
                        reset_stacks_after_card_play=-1)
