from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import TORCH_HEAD


def test_torch_head_has_nine_hp_and_attacks_for_one_each_turn():
    state = new_game(deck=("strike",), hand_size=1, enemy=TORCH_HEAD)
    assert (state.enemy_hp, state.enemy_attack) == (9, 1)
    state = step(state, EndTurn())
    assert state.player_hp == 29


def test_torch_head_has_semantic_embedding():
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(TORCH_HEAD).shape == (16,)
