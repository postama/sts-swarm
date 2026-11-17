"""Source-verified hallway combat and special first-event handling."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (RoomKind, available_event_options, begin_combat,
                           choose_event_option, enter_room, finish_combat,
                           new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, HALLWAY_ENCOUNTER
from spire_rl.game.content.board_game.relics import (DISCARDED_HALLWAY_EVENT,
                                                       SSSERPENT_HEAD)


def test_hallway_draws_next_normal_encounter_without_rewards():
    state = new_run((), {}, player_hp=10, floor_number=3)
    top = state.normal_encounter_deck[0]
    state = start_event(enter_room(state, RoomKind.EVENT), HALLWAY_ENCOUNTER)
    assert available_event_options(state) == ("fight",)
    state = choose_event_option(state, "fight")
    assert state.pending_event_encounter.key == top
    assert state.normal_encounter_deck[0] != top
    assert state.pending_event_encounter_reward.effects == ()
    combat = begin_combat(state, state.pending_event_encounter)
    combat.enemy_hp = 0
    finished = finish_combat(state, combat)
    assert finished.pending_event_encounter is None
    assert finished.pending_gold_rewards == finished.pending_relic_rewards == ()


def test_first_exordium_hallway_is_skipped_and_marked():
    state = new_run((), {}, player_hp=10, gold=1, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    entered = enter_room(state, RoomKind.EVENT)
    assert entered.gold == 3
    skipped = start_event(entered, HALLWAY_ENCOUNTER)
    assert skipped.gold == 1 and skipped.event_replacement_pending
    assert not skipped.event_resolved
    assert skipped.pending_event_encounter is None
    assert skipped.normal_encounter_deck == state.normal_encounter_deck
    assert DISCARDED_HALLWAY_EVENT in skipped.relics


def test_first_hallway_without_ssserpent_head_keeps_gold():
    state = new_run((), {}, player_hp=10, gold=4, floor_number=2)
    skipped = start_event(enter_room(state, RoomKind.EVENT), HALLWAY_ENCOUNTER)
    assert skipped.gold == 4
    assert skipped.event_replacement_pending and not skipped.event_resolved
    assert skipped.normal_encounter_deck == state.normal_encounter_deck
    assert DISCARDED_HALLWAY_EVENT in skipped.relics


def test_hallway_registered_with_deck_and_skip_tokens():
    assert EVENTS[HALLWAY_ENCOUNTER.key] is HALLWAY_ENCOUNTER
    tokens = mechanic_tokens(HALLWAY_ENCOUNTER)
    assert any(token.kind == 225 and token.room_kind == RoomKind.COMBAT
               for token in tokens)
    assert any(token.kind == 226 for token in tokens)
