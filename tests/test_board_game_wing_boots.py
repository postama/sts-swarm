"""Wing Boots crosses three absent paths and then is discarded."""

from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, MapRoom, Resource,
                           RoomKind, RunMap, begin_combat, move_to_map_room,
                           new_run, pay_relic)
from spire_rl.game.content.board_game.relics import RELICS, WING_BOOTS


def _branching_map() -> RunMap:
    rooms = (MapRoom("start", 0, RoomKind.COMBAT),)
    for row in range(1, 5):
        rooms += (MapRoom(f"a{row}", row, RoomKind.EVENT),
                  MapRoom(f"b{row}", row, RoomKind.SHOP))
    paths = (("start", "a1"),)
    for row in range(1, 4):
        paths += ((f"b{row}", f"a{row + 1}"),
                  (f"a{row}", f"a{row + 1}"))
    return RunMap(rooms, paths, "start")


def test_wing_boots_uses_three_charges_only_on_unconnected_moves():
    state = new_run((), {}, player_hp=10, relics=(WING_BOOTS,),
                    run_map=_branching_map())
    assert state.relic_charges == (3,)
    connected = move_to_map_room(state, "a1")
    assert connected.relic_charges == (3,)
    assert move_to_map_room(connected, "a2").relic_charges == (3,)
    after_first = move_to_map_room(state, "b1")
    assert after_first.relic_charges == (2,)
    after_second = move_to_map_room(after_first, "b2")
    assert after_second.relic_charges == (1,)
    after_third = move_to_map_room(after_second, "b3")
    assert after_third.relics == ()
    assert after_third.relic_charges == ()
    assert after_third.map_position == "b3"
    assert move_to_map_room(after_third, "a4").map_position == "a4"
    with pytest.raises(ValueError, match="path override"):
        move_to_map_room(after_third, "b4")
    assert state.relic_charges == (3,)


def test_wing_boots_can_be_paid_while_charged_and_encodes_map_rule():
    state = new_run((), {}, player_hp=10, relics=(WING_BOOTS,))
    assert begin_combat(state, EnemyDefinition("dummy", 5, 0)).relics == (WING_BOOTS,)
    assert pay_relic(state, 0).relics == ()
    assert RELICS[WING_BOOTS.key] is WING_BOOTS
    tokens = mechanic_tokens(WING_BOOTS)
    assert any(token.effect_type == EffectType.IGNORE_MAP_PATHS
               and token.resource == Resource.MAP_PATHS for token in tokens)
    assert any(token.resource == Resource.RELIC_CHARGES
               and token.amount == log1p(3) for token in tokens)
