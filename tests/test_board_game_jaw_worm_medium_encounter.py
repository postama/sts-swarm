"""Medium Jaw Worm uses difficulty one and awards one gold."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, JAW_WORM_MEDIUM


def test_medium_jaw_worm_pattern_and_reward():
    assert ENCOUNTERS[JAW_WORM_MEDIUM.key] is JAW_WORM_MEDIUM
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, JAW_WORM_MEDIUM)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGJawWorm_d1", 10)
    assert [move.key for move in combat.enemy_definition.moves] == [
        "thrash", "chomp", "bellow"]
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == ()
