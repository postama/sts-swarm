"""Establishment's retained-card discount; source: powers/BGEstablishmentPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGEstablishmentPower", (),
                        retained_card_cost_discount_per_stack=1,
                        defer_stacks_until_end_turn=True)
