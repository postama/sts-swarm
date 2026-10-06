from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import JAW_WORM


def test_jaw_worm_bellow_thrash_and_chomp():
    state = new_game(enemy=JAW_WORM)
    assert state.enemy_hp == 8
    state.enemy_move_index = 0
    bellow = step(state, EndTurn())
    assert (bellow.enemy_strength, bellow.enemy_block, bellow.player_hp) == (1, 2, 30)
    bellow.enemy_move_index = 1
    thrash = step(bellow, EndTurn())
    assert (thrash.enemy_block, thrash.player_hp) == (1, 27)
    thrash.enemy_move_index = 2
    chomp = step(thrash, EndTurn())
    assert (chomp.enemy_block, chomp.player_hp) == (0, 23)


def test_jaw_worm_move_set_has_semantic_embedding():
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(JAW_WORM).shape == (16,)
