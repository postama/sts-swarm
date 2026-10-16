"""Different Rows marker; source: powers/BGDifferentRowsPower.java.

The power has no source hooks. Enemy row positions live on encounter members.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGDifferentRowsPower", (), max_stacks=1,
                        marks_different_enemy_rows=True)
