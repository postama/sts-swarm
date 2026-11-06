"""Secret Portal is a one-use upward map traversal marker."""

from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, MapRoom, Resource, RoomKind, RunMap,
                           equip_relic, move_to_map_room, new_run)
from spire_rl.game.content.board_game.relics import RELICS, SECRET_PORTAL, WING_BOOTS
from spire_rl.game.relic_deck import BOARD_GAME_RELIC_DECK


def test_secret_portal_jumps_to_any_higher_room_then_disappears():
    run_map = RunMap((MapRoom("start", 0, RoomKind.EVENT),
                      MapRoom("middle", 1, RoomKind.COMBAT),
                      MapRoom("high", 3, RoomKind.SHOP)),
                     (("start", "middle"),), "start")
    state = equip_relic(new_run((), {}, player_hp=10, run_map=run_map),
                        SECRET_PORTAL)
    jumped = move_to_map_room(state, "high")
    assert jumped.current_room == RoomKind.SHOP
    assert jumped.map_position == "high"
    assert jumped.relics == ()


def test_secret_portal_registry_and_model_input():
    assert RELICS[SECRET_PORTAL.key] is SECRET_PORTAL
    assert SECRET_PORTAL.key not in BOARD_GAME_RELIC_DECK
    tokens = mechanic_tokens(SECRET_PORTAL)
    assert any(token.effect_type == EffectType.TELEPORT_TO_HIGHER_MAP_ROOM
               and token.resource == Resource.MAP_PATHS
               and token.amount == log1p(1) for token in tokens)


def test_secret_portal_is_spent_on_connected_move_without_using_wing_boots():
    run_map = RunMap((MapRoom("start", 0, RoomKind.EVENT),
                      MapRoom("middle", 1, RoomKind.COMBAT)),
                     (("start", "middle"),), "start")
    state = new_run((), {}, player_hp=10, run_map=run_map,
                    relics=(SECRET_PORTAL, WING_BOOTS))
    moved = move_to_map_room(state, "middle")
    assert moved.relics == (WING_BOOTS,)
    assert moved.relic_charges == (3,)
