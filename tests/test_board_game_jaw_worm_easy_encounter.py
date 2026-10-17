"""Easy Jaw Worm uses difficulty zero and the source gold/potion reward."""

from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, JAW_WORM_EASY
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def test_easy_jaw_worm_pattern_and_rewards():
    assert ENCOUNTERS[JAW_WORM_EASY.key] is JAW_WORM_EASY
    run = enter_room(new_run((), {}, player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, JAW_WORM_EASY)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGJawWorm", 8)
    assert [move.key for move in combat.enemy_definition.moves] == [
        "bellow", "thrash", "chomp"]
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
