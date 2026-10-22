"""Persistent Daily Climb rules from the board-game rulebook v2.30, page 21."""

from dataclasses import dataclass

from .definitions import (DailyModifier, Effect, EffectType, Target, Trigger,
                          TriggeredEffect)
from .content.board_game.relics import PRISMATIC_SHARD as PRISMATIC_SHARD_RELIC


@dataclass(frozen=True, slots=True)
class DailyModifierDefinition:
    modifier: DailyModifier
    triggered_effects: tuple[TriggeredEffect, ...]
    prevents_campfire_rest: bool = False
    normal_card_reward_replacement: Effect | None = None
    encounter_relic_reward_replacement: Effect | None = None
    conceals_map_tokens: bool = False
    starting_effects: tuple[Effect, ...] = ()
    distinct_normal_reward_sources: int = 0
    distinct_rare_reward_sources: int = 0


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
    DailyModifier.VINTAGE, (), encounter_relic_reward_replacement=Effect(
        EffectType.GAIN_RANDOM_BOSS_RELIC_REWARDS, 1, Target.SELF))

UNCERTAIN_FUTURE = DailyModifierDefinition(
    DailyModifier.UNCERTAIN_FUTURE, (), conceals_map_tokens=True)

PRISMATIC_SHARD = DailyModifierDefinition(
    DailyModifier.PRISMATIC_SHARD, (), starting_effects=(
        Effect(EffectType.GAIN_SPECIFIC_RELIC, 1, Target.SELF,
               relic=PRISMATIC_SHARD_RELIC),),
    distinct_normal_reward_sources=3,
    distinct_rare_reward_sources=3)

DAILY_MODIFIER_DEFINITIONS = {
    definition.modifier: definition
    for definition in (TERMINAL, NIGHT_TERRORS, DEADLY_EVENTS, INSANITY,
                       TRANSFORMED, VINTAGE, UNCERTAIN_FUTURE,
                       PRISMATIC_SHARD)
}
