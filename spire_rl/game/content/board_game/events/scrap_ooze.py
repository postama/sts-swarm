"""Scrap Ooze; source: events/BGScrapOoze.java.

Each reach takes one normal damage and rolls a six-sided die. Faces 1-2 may
be retried or abandoned, 3-4 award two Gold, and 5-6 award a relic. Die relics
can change or reroll the visible face once; Gambler's Brew chooses a reward.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW
from ..relics import GAMBLING_CHIP, THE_ABACUS, TOOLBOX


_REACH = (Effect(EffectType.TAKE_NORMAL_DAMAGE, 1, Target.SELF),
          Effect(EffectType.ROLL_EVENT_DIE_FACE, 6, Target.SELF))
_GOLD = (Effect(EffectType.GAIN_GOLD, 2, Target.SELF),)
_RELIC = (Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),)
_UP = Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF)
_DOWN = Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF)


EVENT = EventDefinition("BGScrap Ooze", (
    EventOptionDefinition("reach", _REACH, next_stage="result"),
    EventOptionDefinition("leave_initial"),
    EventOptionDefinition("reach_again", _REACH, stage="result",
                          next_stage="result", required_event_die_faces=(1, 2)),
    EventOptionDefinition("leave", stage="result",
                          required_event_die_faces=(1, 2)),
    EventOptionDefinition("take_gold", _GOLD, stage="result",
                          required_event_die_faces=(3, 4)),
    EventOptionDefinition("take_relic", _RELIC, stage="result",
                          required_event_die_faces=(5, 6)),
    EventOptionDefinition("reroll_chip", (
        Effect(EffectType.REROLL_DIE, 0, Target.SELF),
    ), stage="result", next_stage="result", required_relic=GAMBLING_CHIP,
        consumes_event_die_relic_effect=EffectType.REROLL_DIE),
    EventOptionDefinition("abacus_to_gold", (_UP, *_GOLD),
                          stage="result", required_event_die_faces=(2,),
                          required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("abacus_to_relic", (_UP, *_RELIC),
                          stage="result", required_event_die_faces=(4,),
                          required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("abacus_to_retry", (_UP, *_REACH),
                          stage="result", next_stage="result",
                          required_event_die_faces=(6,), required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("toolbox_to_relic", (_DOWN, *_RELIC),
                          stage="result", required_event_die_faces=(1,),
                          required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("toolbox_to_retry", (_DOWN, *_REACH),
                          stage="result", next_stage="result",
                          required_event_die_faces=(3,), required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("toolbox_to_gold", (_DOWN, *_GOLD),
                          stage="result", required_event_die_faces=(5,),
                          required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
    ), stage="result", next_stage="brew", required_potion=GAMBLERS_BREW),
    EventOptionDefinition("brew_gold", _GOLD, stage="brew"),
    EventOptionDefinition("brew_relic", _RELIC, stage="brew"),
))
