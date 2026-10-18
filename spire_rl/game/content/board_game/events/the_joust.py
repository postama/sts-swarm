"""The Joust; source: events/BGTheJoust.java.

Wager two Gold, one payable relic, or one chosen potion. A successful die
roll pays six Gold; after failure, Gambler's Brew can force that payout.
The source locks clickable relics until the event is complete.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW


_ROLL_AND_PAYOUT = (
    Effect(EffectType.ROLL_EVENT_DIE, 4, Target.SELF),
    Effect(EffectType.GAIN_GOLD, 6, Target.SELF,
           required_event_die_success=True),
)


EVENT = EventDefinition("BGTheJoust", (
    EventOptionDefinition("watch", next_stage="wager"),
    EventOptionDefinition("wager_gold", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        *_ROLL_AND_PAYOUT,
    ), stage="wager", next_stage="result", min_gold=2),
    EventOptionDefinition("wager_relic", (
        Effect(EffectType.PAY_CHOSEN_RELIC, 1, Target.SELF),
        *_ROLL_AND_PAYOUT,
    ), stage="wager", next_stage="result", min_payable_relics=1),
    EventOptionDefinition("wager_potion", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
        *_ROLL_AND_PAYOUT,
    ), stage="wager", next_stage="result", min_potions=1),
    EventOptionDefinition("leave", stage="wager"),
    EventOptionDefinition("accept", stage="result"),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
        Effect(EffectType.GAIN_GOLD, 6, Target.SELF),
    ), stage="result", required_event_die_success=False,
        required_potion=GAMBLERS_BREW),
), locks_relic_activation=True)
