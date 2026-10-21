"""Rulebook v2.30: Insanity requires a random Transform after combat."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, EffectType, EnemyDefinition, Resource,
                           RoomKind, RunMode, Trigger, UsePotion, begin_combat,
                           enter_room, finish_combat,
                           finish_neow_daily_blessing, new_run, obtain_card,
                           resolve_daily_random_transform,
                           start_neow_daily_blessing, step)
from spire_rl.game.content.board_game.cards import (CARDS, CLEAVE, DEFEND_RED,
                                                    INJURY, STRIKE_RED)
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.daily_modifiers import INSANITY
from spire_rl.game.rng import RNG


def _won_daily_combat(*, deck, modifiers, seed=0):
    run = new_run(deck, CARDS, player_hp=5, run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset(modifiers), daily_seed=seed,
                  normal_reward_deck=(CLEAVE.key,), reward_card_catalog=CARDS,
                  potions=(FIRE_POTION,))
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    won = step(begin_combat(run, EnemyDefinition("insanity foe", 1, 0)),
               UsePotion(0))
    assert won.winner == "player"
    return finish_combat(run, won)


def test_insanity_transforms_random_noncurse_card_before_next_room():
    finished = _won_daily_combat(
        deck=(STRIKE_RED.key, INJURY.key), modifiers=(DailyModifier.INSANITY,))
    assert finished.pending_daily_random_transforms == 1
    assert finished.deck == (STRIKE_RED.key, INJURY.key)
    with pytest.raises(ValueError, match="Daily random Transform"):
        enter_room(finished, RoomKind.COMBAT)
    transformed = resolve_daily_random_transform(finished)
    assert transformed.deck == (INJURY.key, CLEAVE.key)
    assert transformed.pending_daily_random_transforms == 0
    expected_rng = RNG(0)
    expected_rng.random()
    assert transformed.daily_rng_state == expected_rng.state
    assert enter_room(transformed, RoomKind.COMBAT).current_room == RoomKind.COMBAT


def test_insanity_can_transform_a_card_gained_during_the_reward_window():
    finished = _won_daily_combat(
        deck=(STRIKE_RED.key,), modifiers=(DailyModifier.INSANITY,))
    early = obtain_card(resolve_daily_random_transform(finished), DEFEND_RED)
    late = resolve_daily_random_transform(obtain_card(finished, DEFEND_RED))
    assert early.deck == (CLEAVE.key, DEFEND_RED.key)
    assert late.deck == (STRIKE_RED.key, CLEAVE.key)
    assert finished.deck == (STRIKE_RED.key,)


def test_insanity_does_not_consume_rng_without_transformable_cards():
    finished = _won_daily_combat(
        deck=(INJURY.key,), modifiers=(DailyModifier.INSANITY,), seed=3)
    resolved = resolve_daily_random_transform(finished)
    assert resolved.deck == (INJURY.key,)
    assert resolved.daily_rng_state == finished.daily_rng_state
    assert resolved.pending_daily_random_transforms == 0


def test_terminal_defeat_prevents_insanity_transform():
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=1,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.TERMINAL,
                                             DailyModifier.INSANITY}),
                  potions=(FIRE_POTION,))
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    won = step(begin_combat(run, EnemyDefinition("terminal foe", 1, 0)),
               UsePotion(0))
    defeated = finish_combat(run, won)
    assert defeated.player_hp == 0
    assert defeated.pending_daily_random_transforms == 0


def test_insanity_encodes_random_transform_and_physical_reward_pool():
    tokens = mechanic_tokens(INSANITY)
    timing = next(token for token in tokens if token.trigger == Trigger.COMBAT_END)
    transform = next(token for token in tokens
                     if token.effect_type == EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS
                     and token.resource == Resource.MASTER_DECK_CARDS)
    assert tokens.index(timing) < tokens.index(transform)
    assert transform.amount == math.log1p(1)
    assert any(token.effect_type == EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS
               and token.resource == Resource.NORMAL_REWARD_CARDS for token in tokens)
    assert SemanticEntityEncoder()(INSANITY).shape == (64,)
