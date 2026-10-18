"""The Lab; source: events/BGLab.java.

The first potion is guaranteed. A successful die roll grants a second; after
a failed roll, an owned Gambler's Brew can be spent for that second reward.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW


EVENT = EventDefinition("BGLab", (
    EventOptionDefinition("search", (
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
        Effect(EffectType.ROLL_EVENT_DIE, 4, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF,
               required_event_die_success=True),
    ), next_stage="finish"),
    EventOptionDefinition("claim", stage="finish"),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
    ), stage="finish", required_event_die_success=False,
        required_potion=GAMBLERS_BREW),
))
