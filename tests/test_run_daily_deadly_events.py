"""Rulebook v2.30: Deadly Events loses two HP after each Event."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, Effect, EffectType, EncounterDefinition,
                           EncounterRewardDefinition, EnemyDefinition,
                           EventDefinition, EventOptionDefinition, RelicDefinition,
                           Resource,
                           RoomKind, RunMode, Target, Trigger, UsePotion,
                           begin_combat, choose_event_option, enter_room,
                           finish_combat, finish_daily_event,
                           finish_neow_daily_blessing, claim_event_relic,
                           claim_gold_reward, new_run,
                           start_event, start_neow_daily_blessing, step)
from spire_rl.game import TriggeredEffect
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.daily_modifiers import DEADLY_EVENTS


def _event_run(hp: int):
    run = new_run((), {}, player_hp=hp, player_block=5, run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.DEADLY_EVENTS}),
                  potions=(FIRE_POTION,))
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    return enter_room(run, RoomKind.EVENT)


def test_deadly_events_applies_after_final_event_effects_once():
    event = EventDefinition("staged", (
        EventOptionDefinition("continue", next_stage="last"),
        EventOptionDefinition("take", stage="last", effects=(
            Effect(EffectType.GAIN_GOLD, 3, Target.SELF),)),
    ))
    started = start_event(_event_run(5), event)
    ongoing = choose_event_option(started, "continue")
    assert (ongoing.player_hp, ongoing.player_block, ongoing.gold) == (5, 5, 0)
    completed = choose_event_option(ongoing, "take")
    assert (completed.player_hp, completed.player_block, completed.gold) == (3, 5, 3)
    with pytest.raises(ValueError, match="no active event"):
        choose_event_option(completed, "take")


def test_deadly_events_waits_for_event_combat_and_its_rewards():
    encounter = EncounterDefinition("event foe", (EnemyDefinition("foe", 1, 0),), (0,))
    reward = EncounterRewardDefinition("event gold", gold=3)
    event = EventDefinition("combat event", (EventOptionDefinition(
        "fight", encounter_deck=RoomKind.COMBAT, combat_reward=reward),))
    started = start_event(replace(_event_run(2),
                                  normal_encounter_deck=(encounter.key,),
                                  encounter_catalog={encounter.key: encounter}), event)
    selected = choose_event_option(started, "fight")
    assert selected.player_hp == 2
    won = step(begin_combat(selected, encounter), UsePotion(0))
    assert won.winner == "player"
    finished = finish_combat(selected, won)
    assert finished.player_hp == 2
    assert finished.pending_gold_rewards == (3,)
    with pytest.raises(ValueError, match="resolve Event combat and rewards"):
        finish_daily_event(finished)
    with pytest.raises(ValueError, match="finish Daily Event"):
        enter_room(finished, RoomKind.COMBAT)
    rewarded = claim_gold_reward(finished)
    assert rewarded.gold == 3
    completed = finish_daily_event(rewarded)
    assert completed.player_hp == 0
    assert completed.gold == 3
    with pytest.raises(ValueError, match="defeated player"):
        enter_room(completed, RoomKind.COMBAT)


def test_deadly_events_resolves_relic_heal_before_hp_loss():
    relic = RelicDefinition("healing relic", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (
            Effect(EffectType.HEAL, 3, Target.SELF),)),))
    event = EventDefinition("relic event", (EventOptionDefinition(
        "take", (Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),)),))
    run = replace(_event_run(2), player_max_hp=5,
                  relic_deck=(relic.key,), relic_catalog={relic.key: relic})
    chosen = choose_event_option(start_event(run, event), "take")
    assert chosen.player_hp == 2
    assert chosen.pending_event_relic_key == relic.key
    healed = claim_event_relic(chosen)
    assert healed.player_hp == 5
    finished = finish_daily_event(healed)
    assert finished.player_hp == 3


def test_deadly_events_encodes_timing_hp_loss_and_magnitude():
    tokens = mechanic_tokens(DEADLY_EVENTS)
    timing = next(token for token in tokens if token.trigger == Trigger.EVENT_COMPLETED)
    loss = next(token for token in tokens if token.effect_type == EffectType.LOSE_HP)
    assert tokens.index(timing) < tokens.index(loss)
    assert loss.resource == Resource.PLAYER_HP
    assert loss.amount == math.log1p(2)
    assert SemanticEntityEncoder()(DEADLY_EVENTS).shape == (64,)
