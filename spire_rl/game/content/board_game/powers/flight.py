"""Flight's per-hit damage cap; Source: powers/BGFlightPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGFlight", (), max_stacks=1,
                        incoming_normal_damage_cap=1)
