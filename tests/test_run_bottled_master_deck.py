"""Pinned event pickers exclude Bottled physical master-deck copies."""

import pytest

from spire_rl.game import (BoardGameClass, RoomKind, available_event_options,
                           choose_event_option, enter_room, new_run,
                           obtain_card, remove_deck_card, start_event)
from spire_rl.game.content.board_game.cards import ANGER, DEFEND_RED, FEED, STRIKE_RED
from spire_rl.game.content.board_game.events import (LIVING_WALL,
                                                      PURIFICATION_SHRINE,
                                                      WE_MEET_AGAIN)
from spire_rl.game.content.board_game.relics import ANCHOR


def test_bottled_duplicate_is_protected_by_copy_and_reindexed_after_removal():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    state = new_run((STRIKE_RED.key, STRIKE_RED.key, DEFEND_RED.key), cards,
                    player_hp=10, bottled_deck_indices=frozenset({1}))
    started = start_event(enter_room(state, RoomKind.EVENT), PURIFICATION_SHRINE)
    with pytest.raises(ValueError, match="purgeable"):
        choose_event_option(started, "pray", remove_card_indices=(1,))
    removed = choose_event_option(started, "pray", remove_card_indices=(0,))
    assert removed.deck == (STRIKE_RED.key, DEFEND_RED.key)
    assert removed.bottled_deck_indices == frozenset({0})
    with pytest.raises(ValueError, match="cannot be removed"):
        remove_deck_card(removed, 0)
    appended = obtain_card(removed, STRIKE_RED)
    assert appended.deck == (STRIKE_RED.key, DEFEND_RED.key, STRIKE_RED.key)
    assert appended.bottled_deck_indices == frozenset({0})
    assert remove_deck_card(appended, 2).bottled_deck_indices == frozenset({0})


def test_transform_excludes_bottled_copy_and_preserves_its_index():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    state = new_run((STRIKE_RED.key, DEFEND_RED.key), cards, player_hp=10,
                    bottled_deck_indices=frozenset({0}),
                    normal_reward_deck=(ANGER.key,),
                    reward_card_catalog={ANGER.key: ANGER})
    started = start_event(enter_room(state, RoomKind.EVENT), LIVING_WALL)
    with pytest.raises(ValueError, match="transformable"):
        choose_event_option(started, "change", transform_card_indices=(0,))
    changed = choose_event_option(started, "change", transform_card_indices=(1,))
    assert changed.deck == (STRIKE_RED.key, ANGER.key)
    assert changed.bottled_deck_indices == frozenset({0})
    grown = choose_event_option(started, "grow", upgrade_card_indices=(0,))
    assert grown.deck[0] == STRIKE_RED.upgrade.key
    assert grown.bottled_deck_indices == frozenset({0})


def test_card_trade_requires_an_unbottled_rare_copy():
    cards = {FEED.key: FEED}
    state = new_run((FEED.key,), cards, player_hp=10,
                    bottled_deck_indices=frozenset({0}),
                    relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR})
    started = start_event(enter_room(state, RoomKind.EVENT), WE_MEET_AGAIN)
    assert available_event_options(started) == ("leave",)
    with pytest.raises(ValueError, match="allowed rarity"):
        choose_event_option(started, "give_card", remove_card_indices=(0,))
    with pytest.raises(ValueError, match="bottled card indices"):
        new_run((FEED.key,), cards, player_hp=10,
                bottled_deck_indices=frozenset({1}))


def test_ascension_curse_insertion_shifts_bottled_copy():
    state = new_run((STRIKE_RED.key,), {STRIKE_RED.key: STRIKE_RED},
                    player_hp=10, character=BoardGameClass.IRONCLAD,
                    ascension=5, bottled_deck_indices=frozenset({0}))
    assert state.deck == ("BGAscendersBane", STRIKE_RED.key)
    assert state.bottled_deck_indices == frozenset({1})
