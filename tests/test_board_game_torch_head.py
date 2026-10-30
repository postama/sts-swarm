import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, TORCH_HEAD


def test_torch_head_has_nine_hp_and_attacks_for_one_each_turn():
    state = new_game(deck=("strike",), hand_size=1, enemy=TORCH_HEAD)
    assert (state.enemy_hp, state.enemy_attack) == (9, 1)
    state = step(state, EndTurn())
    assert state.player_hp == 29


def test_torch_head_has_semantic_embedding():
    assert ENEMIES[TORCH_HEAD.key] is TORCH_HEAD
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(TORCH_HEAD))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(TORCH_HEAD).shape == (16,)


def test_torch_head_repeats_attack_after_block_absorbs_first_hit():
    state = new_game(deck=(), enemy=TORCH_HEAD)
    state.block = 1
    first = step(state, EndTurn())
    assert (first.player_hp, first.block, first.enemy_attack) == (30, 0, 1)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_attack) == (29, 1)
