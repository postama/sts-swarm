"""Unused test Louse variants; source: monsters/bgexordium/BGTestLouse.java.

BGExordium.getSummonGreenLouse supplies the same 1W2 and 21W patterns as
BGGreenLouse, with 3 HP and 2 Curl Up in the source constructor. The pinned
source has no encounter or summon registration for BGTestLouse.
"""

from .green_louse import _green_louse


ENEMY = _green_louse("BGTestLouse_1W2", "1W2")
ALT_21W = _green_louse("BGTestLouse_21W", "21W")
VARIANTS = (ENEMY, ALT_21W)
