"""Guardian Mode Shift; source: powers/BGModeShiftPower.java.

The power is an informational marker. BGTheGuardian.java reacts when its Block
breaks while this marker is active.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGMode Shift", (), max_stacks=1,
                        marks_block_break_mode_shift=True)
