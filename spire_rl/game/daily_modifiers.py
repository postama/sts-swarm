"""Persistent Daily Climb rules from the board-game rulebook v2.30, page 21."""

from dataclasses import dataclass

from .definitions import (DailyModifier, Effect, EffectType, Target, Trigger,
                          TriggeredEffect)


@dataclass(frozen=True, slots=True)
class DailyModifierDefinition:
    modifier: DailyModifier
    triggered_effects: tuple[TriggeredEffect, ...]
    prevents_campfire_rest: bool = False
    normal_card_reward_replacement: Effect | None = None
    encounter_card_reward_replacement: Effect | None = None


TERMINAL = DailyModifierDefinition(DailyModifier.TERMINAL, (
    TriggeredEffect(Trigger.COMBAT_END, 1.0, (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
    )),
))

NIGHT_TERRORS = DailyModifierDefinition(
    DailyModifier.NIGHT_TERRORS, (), prevents_campfire_rest=True)

DEADLY_EVENTS = DailyModifierDefinition(DailyModifier.DEADLY_EVENTS, (
    TriggeredEffect(Trigger.EVENT_COMPLETED, 1.0, (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    )),
))

INSANITY = DailyModifierDefinition(DailyModifier.INSANITY, (
    TriggeredEffect(Trigger.COMBAT_END, 1.0, (
        Effect(EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
))

TRANSFORMED = DailyModifierDefinition(
    DailyModifier.TRANSFORMED, (), normal_card_reward_replacement=Effect(
        EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF))

VINTAGE = DailyModifierDefinition(
    DailyModifier.VINTAGE, (), encounter_card_reward_replacement=Effect(
        EffectType.GAIN_RANDOM_RELIC_REWARDS, 1, Target.SELF))

DAILY_MODIFIER_DEFINITIONS = {
    definition.modifier: definition
    for definition in (TERMINAL, NIGHT_TERRORS, DEADLY_EVENTS, INSANITY,
                       TRANSFORMED, VINTAGE)
}
