"""Normal run damage consumes Block before HP, unlike direct HP loss."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, finish_combat,
                           new_game, new_run, start_event)


EVENT = EventDefinition("damage", (
    EventOptionDefinition("normal", (
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 5, Target.SELF),
    )),
    EventOptionDefinition("direct", (
        Effect(EffectType.LOSE_HP, 5, Target.SELF),
    )),
))


def test_run_normal_damage_uses_block_before_hp():
    started = start_event(enter_room(new_run((), {}, player_hp=10,
                                             player_block=3), RoomKind.EVENT),
                          EVENT)
    normal = choose_event_option(started, "normal")
    assert (normal.player_block, normal.player_hp) == (0, 8)
    direct = choose_event_option(started, "direct")
    assert (direct.player_block, direct.player_hp) == (3, 5)


def test_combat_block_carries_into_run_and_can_absorb_event_damage():
    run = new_run((), {}, player_hp=10)
    combat = new_game(player_hp=10)
    combat.enemy_hp = 0
    combat.block = 6
    carried = finish_combat(run, combat)
    assert carried.player_block == 6
    started = start_event(enter_room(carried, RoomKind.EVENT), EVENT)
    result = choose_event_option(started, "normal")
    assert (result.player_block, result.player_hp) == (1, 10)


def test_normal_damage_encodes_hp_block_and_normal_damage_kind():
    tokens = mechanic_tokens(EVENT)
    normal = [token for token in tokens
              if token.effect_type == EffectType.TAKE_NORMAL_DAMAGE]
    assert {token.resource for token in normal} == {
        Resource.PLAYER_HP, Resource.PLAYER_BLOCK}
    assert all(token.damage_kind for token in normal)
    with pytest.raises(ValueError, match="run damage"):
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 0, Target.SELF)
    with pytest.raises(ValueError, match="run damage"):
        Effect(EffectType.TAKE_NORMAL_DAMAGE, 1, Target.ENEMY)
