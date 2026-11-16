"""Purification Shrine's source options use shared master-deck transitions."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ASCENDERS_BANE, PARASITE,
                                                     STRIKE_RED)
from spire_rl.game.content.board_game.events import (EVENTS,
                                                      PURIFICATION_SHRINE)


def _started():
    deck = (STRIKE_RED.key, PARASITE.key, ASCENDERS_BANE.key)
    cards = {card.key: card for card in
             (STRIKE_RED, PARASITE, ASCENDERS_BANE)}
    return start_event(enter_room(new_run(deck, cards, player_hp=10),
                                  RoomKind.EVENT), PURIFICATION_SHRINE)


def test_pray_removes_chosen_purgeable_card():
    started = _started()
    assert available_event_options(started) == ("pray", "cleanse", "leave")
    prayed = choose_event_option(started, "pray", remove_card_indices=(0,))
    assert prayed.deck == (PARASITE.key, ASCENDERS_BANE.key)
    assert prayed.player_hp == 10 and prayed.event_resolved


def test_cleanse_removes_curse_and_preserves_protected_bane():
    result = choose_event_option(_started(), "cleanse")
    assert result.deck == (STRIKE_RED.key, ASCENDERS_BANE.key)
    assert result.player_hp == 8 and result.event_resolved


def test_cleanse_remains_available_without_curses_and_changes_nothing():
    started = start_event(enter_room(new_run(
        (STRIKE_RED.key,), {STRIKE_RED.key: STRIKE_RED}, player_hp=10),
        RoomKind.EVENT), PURIFICATION_SHRINE)
    assert available_event_options(started) == ("pray", "cleanse", "leave")
    cleansed = choose_event_option(started, "cleanse")
    assert cleansed.deck == started.deck
    assert cleansed.player_hp == 10 and cleansed.event_resolved


def test_leave_keeps_deck_and_event_encodes_both_deck_choices():
    started = _started()
    left = choose_event_option(started, "leave")
    assert left.deck == started.deck and left.player_hp == 10
    assert EVENTS[PURIFICATION_SHRINE.key] is PURIFICATION_SHRINE
    tokens = mechanic_tokens(PURIFICATION_SHRINE)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_ALL_MASTER_DECK_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
