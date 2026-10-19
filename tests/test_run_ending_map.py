"""The pinned BGTheEnding source supplies one fixed Act IV map path."""

import pytest

from spire_rl.game import (ActKey, RoomKind, RunRegion, advance_region,
                           ending_map, move_to_map_room, new_run)


@pytest.mark.parametrize("ascension,guardian_room", ((0, RoomKind.EVENT),
                                                     (10, RoomKind.EVENT),
                                                     (11, RoomKind.ELITE),
                                                     (20, RoomKind.ELITE)))
def test_ending_route_and_ascension_branch(ascension, guardian_room):
    state = new_run((), {}, player_hp=10, region=RunRegion.BEYOND,
                    ascension=ascension, act_keys=frozenset(ActKey))
    entered = advance_region(state, RunRegion.ENDING)
    assert entered.run_map == ending_map(ascension)
    assert entered.map_position == "act4_rest"
    assert entered.current_room == RoomKind.CAMPFIRE
    assert tuple((room.row, room.kind) for room in entered.run_map.rooms) == (
        (0, RoomKind.CAMPFIRE), (1, RoomKind.SHOP),
        (2, guardian_room), (3, RoomKind.BOSS))
    shop = move_to_map_room(entered, "act4_shop")
    guardians = move_to_map_room(shop, "act4_guardians")
    boss = move_to_map_room(guardians, "act4_heart")
    assert (shop.current_room, guardians.current_room, boss.current_room) == (
        RoomKind.SHOP, guardian_room, RoomKind.BOSS)
    assert boss.floor_number == 4
    assert state.run_map is None


def test_ending_map_refuses_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        ending_map(21)
