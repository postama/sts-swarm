"""Physical Event draws preserve order and replace first Exordium skips."""

import pytest

from spire_rl.game import (RoomKind, available_event_options,
                           choose_event_option, draw_next_event, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.events import (BIG_FISH,
                                                      DEAD_ADVENTURER,
                                                      HALLWAY_ENCOUNTER,
                                                      MERCHANT_ENCOUNTER)
from spire_rl.game.content.board_game.relics import (DISCARDED_HALLWAY_EVENT,
                                                       DISCARDED_MERCHANT_EVENT,
                                                       SSSERPENT_HEAD)


def test_entering_event_draws_past_two_first_floor_skips():
    keys = (MERCHANT_ENCOUNTER.key, HALLWAY_ENCOUNTER.key, BIG_FISH.key)
    state = new_run((), {}, player_hp=10, gold=1, floor_number=2,
                    relics=(SSSERPENT_HEAD,), event_deck=keys)
    entered = enter_room(state, RoomKind.EVENT)
    assert entered.active_event == BIG_FISH
    assert entered.event_deck == () and entered.event_discard == keys
    assert entered.floor_number == 2 and entered.gold == 1
    assert not entered.event_replacement_pending
    assert DISCARDED_MERCHANT_EVENT in entered.relics
    assert DISCARDED_HALLWAY_EVENT in entered.relics
    assert choose_event_option(entered, "banana").event_resolved


def test_event_deck_keeps_unseen_cards_for_the_next_room():
    keys = (BIG_FISH.key, HALLWAY_ENCOUNTER.key)
    state = new_run((), {}, player_hp=10, floor_number=3, event_deck=keys)
    first = enter_room(state, RoomKind.EVENT)
    assert first.active_event == BIG_FISH
    assert first.event_deck == (HALLWAY_ENCOUNTER.key,)
    assert first.event_discard == (BIG_FISH.key,)
    resolved = choose_event_option(first, "banana")
    second = enter_room(resolved, RoomKind.EVENT)
    assert second.active_event == HALLWAY_ENCOUNTER
    assert second.event_deck == () and second.event_discard == keys


def test_dead_adventurer_waits_for_its_first_floor_choice_before_redraw():
    keys = (DEAD_ADVENTURER.key, BIG_FISH.key)
    state = new_run((), {}, player_hp=10, floor_number=2, event_deck=keys)
    revealed = enter_room(state, RoomKind.EVENT)
    assert revealed.active_event == DEAD_ADVENTURER
    assert revealed.event_deck == (BIG_FISH.key,)
    assert available_event_options(revealed) == ("leave_initial",)
    replacement = choose_event_option(revealed, "leave_initial")
    assert replacement.active_event == BIG_FISH
    assert replacement.event_deck == () and replacement.event_discard == keys


def test_delayed_skip_after_merchant_preserves_one_room_entry_gold():
    keys = (MERCHANT_ENCOUNTER.key, DEAD_ADVENTURER.key, BIG_FISH.key)
    state = new_run((), {}, player_hp=10, gold=1, floor_number=2,
                    relics=(SSSERPENT_HEAD,), event_deck=keys)
    revealed = enter_room(state, RoomKind.EVENT)
    assert revealed.active_event == DEAD_ADVENTURER
    assert revealed.gold == 1 and revealed.event_replacement_pending
    replacement = choose_event_option(revealed, "leave_initial")
    assert replacement.active_event == BIG_FISH
    assert replacement.gold == 1 and replacement.event_discard == keys


def test_exhausted_deck_keeps_replacement_pending_for_explicit_event():
    state = new_run((), {}, player_hp=10, floor_number=2,
                    event_deck=(MERCHANT_ENCOUNTER.key,))
    skipped = enter_room(state, RoomKind.EVENT)
    assert skipped.event_replacement_pending and skipped.active_event is None
    with pytest.raises(ValueError, match="empty"):
        draw_next_event(skipped)
    replacement = start_event(skipped, BIG_FISH)
    assert replacement.active_event == BIG_FISH


def test_event_deck_requires_playable_definitions():
    with pytest.raises(ValueError, match="Event cards"):
        new_run((), {}, player_hp=10, event_deck=("missing",))
