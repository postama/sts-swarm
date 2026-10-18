"""Forgotten Altar; source: events/BGForgottenAltar.java.

The event reveals one randomly chosen payable relic. Offering it draws a new
relic, shedding blood takes 2 normal damage, and smashing the altar draws a
rotating Curse. The source's blood metric mentions maximum HP, but the actual
branch does not change maximum HP.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGForgottenAltar", (
    EventOptionDefinition("offer_relic", (
        Effect(EffectType.PAY_REVEALED_RELIC, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("shed_blood", (
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 2, Target.SELF),
    )),
    EventOptionDefinition("smash", (
        Effect(EffectType.GAIN_ROTATING_CURSES, 1, Target.SELF),
    )),
), reveal_payable_relic=True, locks_relic_activation=True)
