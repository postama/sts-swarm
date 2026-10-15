"""Run map paths, next-row movement, and charged path overrides."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, MapRoom, RelicDefinition,
                           Resource, RoomKind, RunMap, Target, move_to_map_room,
                           new_run)


MAP = RunMap((
    MapRoom("start", 0, RoomKind.COMBAT),
    MapRoom("left", 1, RoomKind.EVENT),
    MapRoom("right", 1, RoomKind.CAMPFIRE),
    MapRoom("top", 2, RoomKind.SHOP),
), (("start", "left"), ("left", "top"), ("right", "top")), "start")

PATH_OVERRIDE = RelicDefinition("test path override", (),
                                passive_effects=(Effect(EffectType.IGNORE_MAP_PATHS,
                                                        1, Target.SELF),),
                                initial_charges=1,
                                consumed_when_charges_deplete=True)


def test_connected_move_keeps_charges_and_unconnected_move_spends_one():
    state = new_run((), {}, player_hp=10, run_map=MAP,
                    relics=(PATH_OVERRIDE,))
    regular = move_to_map_room(state, "left")
    assert regular.map_position == "left"
    assert regular.current_room == RoomKind.EVENT
    assert regular.relic_charges == (1,)
    bypass = move_to_map_room(state, "right")
    assert bypass.map_position == "right"
    assert bypass.current_room == RoomKind.CAMPFIRE
    assert bypass.relics == ()
    assert bypass.relic_charges == ()
    assert move_to_map_room(bypass, "top").map_position == "top"
    assert state.map_position == "start"


def test_map_rejects_illegal_paths_and_requires_a_path_override():
    state = new_run((), {}, player_hp=10, run_map=MAP)
    with pytest.raises(ValueError, match="path override"):
        move_to_map_room(state, "right")
    with pytest.raises(ValueError, match="one row"):
        move_to_map_room(state, "top")
    with pytest.raises(ValueError, match="distinct rooms"):
        RunMap((MapRoom("x", 0, RoomKind.COMBAT),
                MapRoom("x", 1, RoomKind.EVENT)), (), "x")
    with pytest.raises(ValueError, match="one row"):
        RunMap(MAP.rooms, (("start", "top"),), "start")


def test_path_override_is_a_typed_map_resource_in_encoder():
    tokens = mechanic_tokens(PATH_OVERRIDE)
    assert any(token.effect_type == EffectType.IGNORE_MAP_PATHS
               and token.resource == Resource.MAP_PATHS for token in tokens)
    assert any(token.resource == Resource.RELIC_CHARGES for token in tokens)
    with pytest.raises(ValueError, match="path override"):
        Effect(EffectType.IGNORE_MAP_PATHS, 2, Target.SELF)
