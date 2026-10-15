"""One-use map portal can jump upward without spending Wing Boots."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, MapRoom,
                           RelicDefinition, Resource, RoomKind, RunMap, Target,
                           begin_combat, move_to_map_room, new_run)
from spire_rl.game.content.board_game.relics import WING_BOOTS


PORTAL = RelicDefinition("test portal", (), passive_effects=(
    Effect(EffectType.TELEPORT_TO_HIGHER_MAP_ROOM, 1, Target.SELF),
))
MAP = RunMap((MapRoom("start", 0, RoomKind.COMBAT),
              MapRoom("middle", 1, RoomKind.EVENT),
              MapRoom("side", 1, RoomKind.SHOP),
              MapRoom("top", 2, RoomKind.CAMPFIRE)),
             (("start", "middle"), ("middle", "top")), "start")


def test_portal_jumps_above_without_using_wing_boots():
    state = new_run((), {}, player_hp=10, run_map=MAP,
                    relics=(PORTAL, WING_BOOTS))
    jumped = move_to_map_room(state, "top")
    assert jumped.map_position == "top"
    assert jumped.current_room == RoomKind.CAMPFIRE
    assert jumped.relics == (WING_BOOTS,)
    assert jumped.relic_charges == (3,)
    assert state.relics == (PORTAL, WING_BOOTS)


def test_portal_is_consumed_even_when_connected_path_is_chosen():
    state = new_run((), {}, player_hp=10, run_map=MAP, relics=(PORTAL,))
    moved = move_to_map_room(state, "middle")
    assert moved.relics == ()
    with pytest.raises(ValueError, match="above"):
        move_to_map_room(state, "start")


def test_portal_effect_is_typed_and_uses_map_resource():
    state = new_run((), {}, player_hp=10, relics=(PORTAL,))
    assert begin_combat(state, EnemyDefinition("dummy", 5, 0)).relics == (PORTAL,)
    tokens = mechanic_tokens(PORTAL)
    assert any(token.effect_type == EffectType.TELEPORT_TO_HIGHER_MAP_ROOM
               and token.resource == Resource.MAP_PATHS for token in tokens)
    with pytest.raises(ValueError, match="map teleport"):
        Effect(EffectType.TELEPORT_TO_HIGHER_MAP_ROOM, 2, Target.SELF)
