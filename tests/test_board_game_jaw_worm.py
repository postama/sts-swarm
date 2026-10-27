import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, new_game, step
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
    tokens = mechanic_tokens(JAW_WORM)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.resource == Resource.ENEMY_BLOCK
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(3) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(JAW_WORM).shape == (16,)


def test_jaw_worm_die_faces_select_source_move_pairs():
    for seed, roll, move in ((3, 1, 0), (11, 2, 0),
                             (4, 3, 1), (1, 4, 1),
                             (13, 5, 2), (0, 6, 2)):
        state = new_game(seed=seed, deck=(), enemy=JAW_WORM)
        assert (state.enemy_roll, state.enemy_move_index) == (roll, move)


def test_jaw_worm_thrash_uses_player_block_before_hp():
    state = new_game(seed=4, deck=(), enemy=JAW_WORM)
    assert state.enemy_move_index == 1
    state.block = 1
    after = step(state, EndTurn())
    assert (after.player_hp, after.enemy_block) == (state.player_hp - 1, 1)
