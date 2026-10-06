from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import FAT_GREMLIN


def test_fat_gremlin_solo_attack():
    state = new_game(enemy=FAT_GREMLIN)
    assert (state.enemy_hp, state.enemy_attack) == (3, 1)
    assert step(state, EndTurn()).player_hp == 29
