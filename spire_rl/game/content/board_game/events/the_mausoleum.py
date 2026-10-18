"""The Mausoleum; source: events/BGTheMausoleum.java.

The relic is equipped before the die roll. On failure the player may consume
Gambler's Brew to avoid the otherwise mandatory random Curse.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW


EVENT = EventDefinition("BGTheMausoleum", (
    EventOptionDefinition("rummage", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), next_stage="roll"),
    EventOptionDefinition("leave"),
    EventOptionDefinition("roll", (
        Effect(EffectType.ROLL_EVENT_DIE, 4, Target.SELF),
    ), stage="roll", next_stage="result"),
    EventOptionDefinition("claim", (
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF,
               required_event_die_success=False),
    ), stage="result"),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
    ), stage="result", required_event_die_success=False,
        required_potion=GAMBLERS_BREW),
))
