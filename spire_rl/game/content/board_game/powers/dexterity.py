"""Persistent Dexterity; source: powers/BGDexterityPower.java."""

from ....definitions import PowerDefinition


POWER = PowerDefinition("BGDexterity", (), max_stacks=999,
                        tracks_player_dexterity=True)
