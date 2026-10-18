"""Wheel of Change; source: events/BGGremlinWheelGame.java.

The six faces award four Gold, a relic reward, a full heal, a Curse, one
chosen card removal, or two unblocked HP loss. Die relics shift or reroll the
visible face; Gambler's Brew lets the player choose any of the six outcomes.
The source's Curse path obtains the second rotating Curse draw and removes
the first physical copy.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)
from ..potions import GAMBLERS_BREW
from ..relics import GAMBLING_CHIP, THE_ABACUS, TOOLBOX


_OUTCOMES = {
    1: (Effect(EffectType.GAIN_GOLD, 4, Target.SELF),),
    2: (Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 1, Target.SELF),),
    3: (Effect(EffectType.HEAL_TO_MAX_HP, 0, Target.SELF),),
    4: (Effect(EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST,
               1, Target.SELF),),
    5: (Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),),
    6: (Effect(EffectType.LOSE_HP, 2, Target.SELF),),
}


def _shift_options(label, relic, adjustment, step):
    return tuple(EventOptionDefinition(
        f"{label}_{face}",
        (adjustment, *_OUTCOMES[(face - 1 + step) % 6 + 1]),
        stage="result", required_event_die_faces=(face,), required_relic=relic,
    ) for face in range(1, 7))


EVENT = EventDefinition("BGWheel of Change", (
    EventOptionDefinition("spin", (
        Effect(EffectType.ROLL_EVENT_DIE_FACE, 6, Target.SELF),
    ), next_stage="result"),
    *(EventOptionDefinition(f"take_{face}", effects, stage="result",
                            required_event_die_faces=(face,))
      for face, effects in _OUTCOMES.items()),
    EventOptionDefinition("reroll_chip", (
        Effect(EffectType.REROLL_DIE, 0, Target.SELF),
    ), stage="result", next_stage="result", required_relic=GAMBLING_CHIP,
        consumes_event_die_relic_effect=EffectType.REROLL_DIE),
    *_shift_options("abacus", THE_ABACUS,
                    Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF), 1),
    *_shift_options("toolbox", TOOLBOX,
                    Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF), -1),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
    ), stage="result", next_stage="brew", required_potion=GAMBLERS_BREW),
    *(EventOptionDefinition(f"brew_{face}", effects, stage="brew")
      for face, effects in _OUTCOMES.items()),
))
