"""Charon's Ashes' opening window; source: powers/BGTriggerCharonsAshesPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGTriggerCharonsAshesPower", (), max_stacks=1,
                        expires_after_end_turn=True,
                        expires_on_manual_card_play=True)
