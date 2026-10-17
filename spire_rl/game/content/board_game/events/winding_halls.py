"""Winding Halls; source: events/BGWindingHalls.java.

After its introductory screen the mod offers two normal reward cards,
healing plus a Curse, or 2 HP loss. The first branch's metric records
HP loss but its executable transition does not apply that loss.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGWindingHalls", (
    EventOptionDefinition("embrace_madness", (
        Effect(EffectType.GAIN_RANDOM_NORMAL_CARDS, 2, Target.SELF),
    )),
    EventOptionDefinition("writhe", (
        Effect(EffectType.HEAL, 3, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
    EventOptionDefinition("hp", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    )),
))
