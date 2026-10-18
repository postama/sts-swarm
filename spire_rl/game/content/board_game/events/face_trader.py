"""Face Trader; source: events/BGFaceTrader.java.

The reachable mod UI offers a relic trade: draw and equip a relic, then choose
one payable owned relic to surrender. Its touch and leave branches have no
selectable dialog options in the pinned source.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGFaceTrader", (
    EventOptionDefinition("trade", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.PAY_RELIC, 1, Target.SELF),
    )),
), locks_relic_activation=True)
