"""Dead Adventurer; source: events/BGDeadAdventurer.java.

Search rolls one die: 1-2 fights the next elite for two Gold and a relic,
3-4 gains two Gold, and 5-6 obtains the next physical relic. The three die
relics and Gambler's Brew can change the result before it resolves.
On the first Exordium Event floor, the source reveals only a leave choice;
choosing it redraws an Event in the same room.
"""

from ....definitions import (Effect, EffectType, EncounterRewardDefinition,
                             EventDefinition, EventOptionDefinition, RoomKind,
                             Target)
from ..potions import GAMBLERS_BREW
from ..relics import GAMBLING_CHIP, SSSERPENT_HEAD, THE_ABACUS, TOOLBOX


_ELITE_REWARD = EncounterRewardDefinition("Dead Adventurer Elite", gold=2, relic=True)
_GOLD = (Effect(EffectType.GAIN_GOLD, 2, Target.SELF),)
_RELIC = (Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),)
_UP = Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF)
_DOWN = Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF)


EVENT = EventDefinition("BGDeadAdventurer", (
    EventOptionDefinition("search", (
        Effect(EffectType.ROLL_EVENT_DIE_FACE, 6, Target.SELF),
    ), next_stage="result"),
    EventOptionDefinition("leave_initial"),
    EventOptionDefinition("fight", stage="result",
                          required_event_die_faces=(1, 2),
                          encounter_deck=RoomKind.ELITE,
                          combat_reward=_ELITE_REWARD),
    EventOptionDefinition("take_gold", _GOLD, stage="result",
                          required_event_die_faces=(3, 4)),
    EventOptionDefinition("take_relic", _RELIC, stage="result",
                          required_event_die_faces=(5, 6)),
    EventOptionDefinition("reroll_chip", (
        Effect(EffectType.REROLL_DIE, 0, Target.SELF),
    ), stage="result", next_stage="result", required_relic=GAMBLING_CHIP,
        consumes_event_die_relic_effect=EffectType.REROLL_DIE),
    EventOptionDefinition("abacus_to_gold", (_UP, *_GOLD), stage="result",
                          required_event_die_faces=(2,), required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("abacus_to_relic", (_UP, *_RELIC), stage="result",
                          required_event_die_faces=(4,), required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP),
    EventOptionDefinition("abacus_to_fight", (_UP,), stage="result",
                          required_event_die_faces=(6,), required_relic=THE_ABACUS,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_UP,
                          encounter_deck=RoomKind.ELITE,
                          combat_reward=_ELITE_REWARD),
    EventOptionDefinition("toolbox_to_relic", (_DOWN, *_RELIC), stage="result",
                          required_event_die_faces=(1,), required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("toolbox_to_fight", (_DOWN,), stage="result",
                          required_event_die_faces=(3,), required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN,
                          encounter_deck=RoomKind.ELITE,
                          combat_reward=_ELITE_REWARD),
    EventOptionDefinition("toolbox_to_gold", (_DOWN, *_GOLD), stage="result",
                          required_event_die_faces=(5,), required_relic=TOOLBOX,
                          consumes_event_die_relic_effect=EffectType.ADJUST_DIE_DOWN),
    EventOptionDefinition("use_gamblers_brew", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
    ), stage="result", next_stage="brew", required_potion=GAMBLERS_BREW),
    EventOptionDefinition("brew_fight", stage="brew",
                          encounter_deck=RoomKind.ELITE,
                          combat_reward=_ELITE_REWARD),
    EventOptionDefinition("brew_gold", _GOLD, stage="brew"),
    EventOptionDefinition("brew_relic", _RELIC, stage="brew"),
), first_exordium_floor_skip=True,
    first_exordium_skip_refund_relic=SSSERPENT_HEAD,
    first_exordium_skip_refund_gold=2,
    first_exordium_skip_option="leave_initial")
