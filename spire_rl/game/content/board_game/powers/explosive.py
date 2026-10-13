"""Exploder countdown; source: powers/BGExplosivePower.java.

The source decrements from three to one, while BGExploder's scripted third move
deals blast damage and defeats the enemy.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("Explosive", (), max_stacks=3,
                        decrement_stacks_on_enemy_turn_end=True)
