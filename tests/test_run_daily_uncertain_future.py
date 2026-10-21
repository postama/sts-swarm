"""Rulebook v2.30 p21: Uncertain Future reveals tokens on arrival."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, MapRoom, MapRoomObservation,
                           Resource, RoomKind, RunMap, RunMode,
                           finish_neow_daily_blessing, move_to_map_room,
                           new_run, observable_map_rooms,
                           start_neow_daily_blessing)
from spire_rl.game.daily_modifiers import UNCERTAIN_FUTURE


MAP = RunMap((
    MapRoom("start", 0, RoomKind.COMBAT, map_token=False),
    MapRoom("left", 1, RoomKind.EVENT, map_token=True),
    MapRoom("right", 1, RoomKind.CAMPFIRE, map_token=True),
    MapRoom("boss", 2, RoomKind.BOSS, map_token=False),
), (("start", "left"), ("start", "right"),
    ("left", "boss"), ("right", "boss")), "start")


def _daily_run():
    state = new_run((), {}, player_hp=10, run_map=MAP, run_mode=RunMode.DAILY,
                    daily_modifiers=frozenset({DailyModifier.UNCERTAIN_FUTURE}))
    return finish_neow_daily_blessing(start_neow_daily_blessing(state))


def test_unvisited_token_kinds_are_hidden_but_fixed_rooms_are_visible():
    state = _daily_run()
    assert state.run_map.room("left").kind == RoomKind.EVENT
    assert observable_map_rooms(state) == (
        MapRoomObservation("start", 0, RoomKind.COMBAT, False),
        MapRoomObservation("left", 1, None, None),
        MapRoomObservation("right", 1, None, None),
        MapRoomObservation("boss", 2, RoomKind.BOSS, False),
    )
    assert state.run_map.paths == MAP.paths
    assert state.map_revealed_positions == frozenset({"start"})


def test_entering_a_token_reveals_only_that_room_and_replays_deterministically():
    state = _daily_run()
    entered = move_to_map_room(state, "left")
    assert entered.current_room == RoomKind.EVENT
    assert entered.map_revealed_positions == frozenset({"start", "left"})
    visible = {room.key: room for room in observable_map_rooms(entered)}
    assert visible["left"].kind == RoomKind.EVENT
    assert visible["right"].kind is None
    assert move_to_map_room(state, "left") == entered
    assert observable_map_rooms(state)[1].kind is None


def test_standard_maps_and_encoder_keep_observation_semantics():
    standard = new_run((), {}, player_hp=10, run_map=MAP)
    assert tuple(room.kind for room in observable_map_rooms(standard)) == (
        RoomKind.COMBAT, RoomKind.EVENT, RoomKind.CAMPFIRE, RoomKind.BOSS)
    assert observable_map_rooms(new_run((), {}, player_hp=10)) == ()
    hidden = observable_map_rooms(_daily_run())[1]
    tokens = mechanic_tokens(hidden)
    assert any(token.kind == 290 and token.resource == Resource.MAP_PATHS
               for token in tokens)
    assert all(token.room_kind == 0 for token in tokens)
    modifier_tokens = mechanic_tokens(UNCERTAIN_FUTURE)
    assert any(token.kind == 290 and token.resource == Resource.MAP_PATHS
               for token in modifier_tokens)
    assert SemanticEntityEncoder()(hidden).shape == (64,)
    assert SemanticEntityEncoder()(UNCERTAIN_FUTURE).shape == (64,)
