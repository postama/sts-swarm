"""Registered Red Slaver uses DV3 and awards one gold."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, RED_SLAVER


def test_red_slaver_dv3_pattern_and_reward():
    assert ENCOUNTERS[RED_SLAVER.key] is RED_SLAVER
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, RED_SLAVER)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGRedSlaver", 10)
    assert [move.key for move in combat.enemy_definition.moves] == [
        "entangle", "scrape", "stab"]
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
