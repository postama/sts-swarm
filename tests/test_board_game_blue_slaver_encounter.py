"""Registered Blue Slaver uses the stronger W3D die table and two gold."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import BLUE_SLAVER, ENCOUNTERS


def test_blue_slaver_w3d_pattern_and_reward():
    assert ENCOUNTERS[BLUE_SLAVER.key] is BLUE_SLAVER
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, BLUE_SLAVER)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGBlueSlaver_W3D", 10)
    assert [move.key for move in combat.enemy_definition.moves] == [
        "rake_weak", "sweep_3", "stab_3_dazed"]
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
