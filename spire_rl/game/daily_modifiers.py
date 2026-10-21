"""Persistent Daily Climb rules from the board-game rulebook v2.30, page 21."""

from dataclasses import dataclass

from .definitions import (DailyModifier, Effect, EffectType, Target, Trigger,
                          TriggeredEffect)


@dataclass(frozen=True, slots=True)
class DailyModifierDefinition:
    modifier: DailyModifier
    triggered_effects: tuple[TriggeredEffect, ...]


TERMINAL = DailyModifierDefinition(DailyModifier.TERMINAL, (
    TriggeredEffect(Trigger.COMBAT_END, 1.0, (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
    )),
))


DAILY_MODIFIER_DEFINITIONS = {TERMINAL.modifier: TERMINAL}
