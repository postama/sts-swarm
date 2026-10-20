"""Rulebook v2.30 page 4 reshuffles card rewards at Acts II and III."""

from collections import Counter
from dataclasses import replace
import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ACT_CARD_REWARD_SHUFFLE, ActKey, BoardGameClass,
                           Resource, RunRegion, advance_region, new_run,
                           open_normal_card_pack, skip_normal_card_pack)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP, CLEAVE, FEED
from spire_rl.game.rng import RNG


def test_next_act_shuffles_remaining_and_skipped_normal_cards_only():
    deck = (ANGER.key, BACKFLIP.key, CLEAVE.key, ANGER.key, BACKFLIP.key)
    run = new_run((), {}, player_hp=10, normal_reward_deck=deck,
                  rare_reward_deck=(FEED.key,), normal_reward_seed=9)
    shown = open_normal_card_pack(replace(run, pending_normal_card_packs=1))
    skipped = skip_normal_card_pack(shown)
    assert Counter(skipped.normal_reward_deck) == Counter(deck)

    rng = RNG(skipped.normal_reward_rng_state)
    expected = list(skipped.normal_reward_deck)
    rng.shuffle(expected)
    city = advance_region(skipped, RunRegion.CITY)
    assert city.normal_reward_deck == tuple(expected)
    assert city.normal_reward_deck != skipped.normal_reward_deck
    assert city.normal_reward_rng_state == rng.state
    assert city.rare_reward_deck == skipped.rare_reward_deck
    assert city.colorless_reward_deck == skipped.colorless_reward_deck
    assert city == advance_region(skipped, RunRegion.CITY)
    assert run.normal_reward_deck == deck

    beyond = advance_region(city, RunRegion.BEYOND)
    assert Counter(beyond.normal_reward_deck) == Counter(deck)
    assert beyond.normal_reward_rng_state != city.normal_reward_rng_state
    ending = advance_region(replace(beyond, act_keys=frozenset(ActKey)),
                            RunRegion.ENDING)
    assert ending.normal_reward_deck == beyond.normal_reward_deck
    assert ending.normal_reward_rng_state == beyond.normal_reward_rng_state


def test_initial_physical_shuffle_advances_reward_rng_before_next_act():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                  normal_reward_seed=17)
    assert run.normal_reward_rng_state != RNG(17).state
    city = advance_region(run, RunRegion.CITY)
    assert Counter(city.normal_reward_deck) == Counter(run.normal_reward_deck)
    assert city.normal_reward_rng_state != run.normal_reward_rng_state


def test_act_reward_shuffle_rule_encodes_deck_and_destinations():
    rule = ACT_CARD_REWARD_SHUFFLE
    assert rule.destinations == (RunRegion.CITY, RunRegion.BEYOND)
    assert rule.includes_skipped_cards
    tokens = mechanic_tokens(rule)
    assert any(token.kind == 284 and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert {token.amount for token in tokens if token.kind == 285} == {
        math.log1p(int(RunRegion.CITY)), math.log1p(int(RunRegion.BEYOND))}
    assert any(token.kind == 286 and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert SemanticEntityEncoder()(rule).shape == (64,)
