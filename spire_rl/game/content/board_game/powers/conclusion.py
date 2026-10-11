"""Conclude's temporary card-play restriction; source: powers/BGConclusionPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGConclusionPower", (), blocks_card_play=True,
                        expires_after_end_turn=True, max_stacks=1)
