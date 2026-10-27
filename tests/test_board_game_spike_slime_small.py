import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIKE_SLIME_SMALL


def test_small_spike_slime_has_three_hp_and_attacks_for_one():
    assert ENEMIES[SPIKE_SLIME_SMALL.key] is SPIKE_SLIME_SMALL
    state = new_game(enemy=SPIKE_SLIME_SMALL)
    assert (state.enemy_hp, state.enemy_attack) == (3, 1)
    after = step(state, EndTurn())
    assert after.player_hp == state.player_hp - 1


def test_small_spike_slime_attack_uses_block_before_hp():
    state = new_game(enemy=SPIKE_SLIME_SMALL)
    state.block = 1
    blocked = step(state, EndTurn())
    assert (blocked.player_hp, blocked.block) == (state.player_hp, 0)
    following = step(blocked, EndTurn())
    assert following.player_hp == state.player_hp - 1


def test_small_spike_slime_encoder_keeps_hp_and_damage_quantities():
    tokens = mechanic_tokens(SPIKE_SLIME_SMALL)
    assert any(token.kind == 6 and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(1) for token in tokens)
