"""Secret Portal event grants its one-use map traversal relic."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, MapRoom, Resource, RoomKind, RunMap,
                           available_event_options, choose_event_option,
                           enter_room, move_to_map_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, SECRET_PORTAL
from spire_rl.game.content.board_game.relics import SECRET_PORTAL as PORTAL_RELIC
from spire_rl.game.content.board_game.relics import WING_BOOTS


def test_secret_portal_event_grants_marker_then_map_move_consumes_it():
    run_map = RunMap((MapRoom("start", 0, RoomKind.EVENT),
                      MapRoom("middle", 1, RoomKind.COMBAT),
                      MapRoom("high", 3, RoomKind.SHOP)),
                     (("start", "middle"),), "start")
    room = enter_room(new_run((), {}, player_hp=10, run_map=run_map),
                      RoomKind.EVENT)
    started = start_event(room, SECRET_PORTAL)
    assert available_event_options(started) == ("take_portal",)
    chosen = choose_event_option(started, "take_portal")
    assert chosen.relics == (PORTAL_RELIC,)
    assert chosen.event_resolved
    jumped = move_to_map_room(chosen, "high")
    assert jumped.map_position == "high"
    assert jumped.current_room == RoomKind.SHOP
    assert jumped.relics == ()
    assert room.relics == ()


def test_secret_portal_event_is_registered_and_encodes_granted_map_mechanic():
    assert EVENTS[SECRET_PORTAL.key] is SECRET_PORTAL
    assert len(SECRET_PORTAL.options) == 1
    tokens = mechanic_tokens(SECRET_PORTAL)
    assert any(token.effect_type == EffectType.GAIN_SPECIFIC_RELIC
               and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.TELEPORT_TO_HIGHER_MAP_ROOM
               and token.resource == Resource.MAP_PATHS
               for token in tokens)


def test_secret_portal_event_marker_is_spent_on_next_connected_move():
    run_map = RunMap((MapRoom("start", 0, RoomKind.EVENT),
                      MapRoom("next", 1, RoomKind.COMBAT)),
                     (("start", "next"),), "start")
    room = enter_room(new_run((), {}, player_hp=10, run_map=run_map,
                              relics=(WING_BOOTS,)), RoomKind.EVENT)
    chosen = choose_event_option(start_event(room, SECRET_PORTAL),
                                 "take_portal")
    moved = move_to_map_room(chosen, "next")
    assert moved.relics == (WING_BOOTS,)
    assert moved.relic_charges == (3,)
