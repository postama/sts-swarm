"""Curiosity; source: powers/BGCuriosityPower.java.

The printed text scales attacks with the player's Powers currently in play.
The pinned mod grants uncapped Strength on each Power play and marks removal
when a Power leaves play as unfinished.
"""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGCuriosityPower", (),
                        enemy_attack_bonus_per_player_power_in_play=1)
