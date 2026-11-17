"""Knowing Skull permits at most two distinct one-HP rewards."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_card_choice,
                           choose_event_option, enter_room, new_run,
                           skip_event_card_choice, start_event)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP, STRIKE_RED
from spire_rl.game.content.board_game.events import EVENTS, KNOWING_SKULL
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.relics import SOZU


def _started(*, block=0, relics=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, player_block=block, relics=relics,
        potion_deck=(BLOCK_POTION.key,),
        normal_reward_deck=(ANGER.key, BACKFLIP.key, STRIKE_RED.key),
        reward_card_catalog={card.key: card for card in
                             (ANGER, BACKFLIP, STRIKE_RED)}),
        RoomKind.EVENT), KNOWING_SKULL)
    assert available_event_options(started) == ("ask",)
    return choose_event_option(started, "ask")


def test_two_distinct_rewards_cost_hp_and_end_event():
    first = choose_event_option(_started(block=3), "first_gold")
    assert first.gold == 3 and first.player_hp == 9 and first.player_block == 3
    assert available_event_options(first) == (
        "after_gold_potion", "after_gold_card", "after_gold_leave")
    with pytest.raises(ValueError, match="unknown event option"):
        choose_event_option(first, "first_gold")
    second = choose_event_option(first, "after_gold_potion")
    assert second.gold == 3 and second.player_hp == 8
    assert second.pending_potion_rewards == (BLOCK_POTION,)
    assert second.event_resolved


def test_card_reward_offers_three_physical_previews():
    first = choose_event_option(_started(), "first_card")
    assert first.player_hp == 9
    assert first.pending_event_card_options == (
        ANGER.key, BACKFLIP.key, STRIKE_RED.key)
    assert available_event_options(first) == ()
    with pytest.raises(ValueError, match="pending event reward"):
        choose_event_option(first, "after_card_gold")
    claimed = claim_event_card_choice(first, 1)
    assert claimed.deck == (BACKFLIP.key,)
    second = choose_event_option(claimed, "after_card_gold")
    assert second.player_hp == 8 and second.gold == 3
    assert second.deck == (BACKFLIP.key,) and second.event_resolved


def test_declining_card_offer_keeps_physical_cards_and_allows_second_reward():
    first = choose_event_option(_started(), "first_card")
    skipped = skip_event_card_choice(first)
    assert skipped.deck == ()
    assert skipped.normal_reward_deck == (
        ANGER.key, BACKFLIP.key, STRIKE_RED.key)
    assert available_event_options(skipped) == (
        "after_card_potion", "after_card_gold", "after_card_leave")
    second = choose_event_option(skipped, "after_card_gold")
    assert (second.player_hp, second.gold) == (8, 3)


def test_player_can_leave_after_one_reward():
    first = choose_event_option(_started(), "first_potion")
    assert first.pending_potion_rewards == (BLOCK_POTION,)
    left = choose_event_option(first, "after_potion_leave")
    assert left.player_hp == 9 and left.event_resolved


def test_sozu_still_charges_hp_but_prevents_potion_draw():
    started = _started(relics=(SOZU,))
    first = choose_event_option(started, "first_potion")
    assert first.player_hp == 9
    assert first.pending_potion_rewards == ()
    assert first.potion_deck == started.potion_deck
    assert available_event_options(first) == (
        "after_potion_gold", "after_potion_card", "after_potion_leave")


def test_catalog_and_encoder_represent_ordered_distinct_choices():
    assert EVENTS[KNOWING_SKULL.key] is KNOWING_SKULL
    tokens = mechanic_tokens(KNOWING_SKULL)
    assert sum(token.kind == 211 for token in tokens) == len(KNOWING_SKULL.options)
    assert sum(token.kind == 219 for token in tokens) == 3
    for effect, resource in ((EffectType.LOSE_HP, Resource.PLAYER_HP),
                             (EffectType.GAIN_GOLD, Resource.PLAYER_GOLD),
                             (EffectType.GAIN_RANDOM_POTIONS,
                              Resource.OWNED_POTIONS),
                             (EffectType.OFFER_NORMAL_CARD_CHOICE,
                              Resource.NORMAL_REWARD_CARDS)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
