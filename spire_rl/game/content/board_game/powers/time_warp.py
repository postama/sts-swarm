"""Time Eater's card-play limit; source: powers/BGTimeWarpPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGTimeWarpPower", (), card_play_budget=True,
                        replace_stacks_on_apply=True)
