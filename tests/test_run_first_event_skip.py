"""The source's first Exordium event exception is shared by several events."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EventDefinition, EventOptionDefinition, RoomKind,
                           RunRegion, advance_region, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.relics import (DISCARDED_HALLWAY_EVENT,
                                                       SSSERPENT_HEAD)


SKIPPED = EventDefinition(
    "skipped event", (EventOptionDefinition("continue"),),
    first_exordium_floor_skip=True,
    first_exordium_skip_marker=DISCARDED_HALLWAY_EVENT,
    first_exordium_skip_refund_relic=SSSERPENT_HEAD,
    first_exordium_skip_refund_gold=2,
)


def test_first_exordium_event_skips_and_refunds_room_entry_gold():
    state = new_run((), {}, player_hp=10, gold=3, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    entered = enter_room(state, RoomKind.EVENT)
    assert entered.gold == 5
    skipped = start_event(entered, SKIPPED)
    assert skipped.gold == 3
    assert skipped.event_replacement_pending and not skipped.event_resolved
    assert skipped.active_event is None
    assert DISCARDED_HALLWAY_EVENT in skipped.relics
    assert skipped.normal_encounter_deck == state.normal_encounter_deck
    assert start_event(enter_room(new_run((), {}, player_hp=10,
                                         floor_number=2), RoomKind.EVENT), SKIPPED).gold == 0


def test_other_floors_and_regions_keep_event_and_floor_resets_at_new_act():
    state = new_run((), {}, player_hp=10, relics=(SSSERPENT_HEAD,))
    event = start_event(enter_room(state, RoomKind.EVENT), SKIPPED)
    assert event.active_event is SKIPPED
    assert event.gold == 2
    city = advance_region(new_run((), {}, player_hp=10, floor_number=7), RunRegion.CITY)
    assert city.floor_number == 1
    city_event = start_event(enter_room(new_run((), {}, player_hp=10,
                                                region=RunRegion.CITY,
                                                floor_number=2), RoomKind.EVENT), SKIPPED)
    assert city_event.active_event is SKIPPED


def test_skip_rule_has_mechanics_tokens():
    tokens = mechanic_tokens(SKIPPED)
    assert any(token.kind == 226 for token in tokens)
    assert any(token.kind == 227 and token.resource for token in tokens)
    assert any(token.kind == 228 and token.resource for token in tokens)
