"""Snecko's next-card Energy threshold. Source: powers/BGConfusionPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGConfusion", (), max_stacks=3,
                        replace_stacks_on_apply=True,
                        next_card_energy_cost_per_stack=1,
                        consume_on_card_play=True)
