"""Nemesis Intangible; source: powers/BGIntangiblePower.java.

The source skips its first end-of-turn removal and removes the power at the
next enemy turn end. BGNemesis.java applies it after its move. Printed board
game text also prevents HP loss, including Poison; the Java damage hook does
not cover that case. The registry key distinguishes this enemy power from the
player's BGIntangible HP cap.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGIntangibleEnemy", (), max_stacks=1,
                        negate_incoming_damage=True,
                        negate_incoming_hp_loss=True,
                        enemy_turn_ends_to_expire=2)
