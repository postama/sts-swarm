"""Accursed Blacksmith; source: events/BGAccursedBlacksmith.java.

Forge costs 2 HP and upgrades one selected card. Rummage equips a relic,
then rolls for a Curse; Gambler's Brew can avert a failed roll's Curse.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW


EVENT = EventDefinition("BGAccursed Blacksmith", (
    EventOptionDefinition("forge", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_upgradable_cards=1),
    EventOptionDefinition("rummage", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), next_stage="roll"),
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
