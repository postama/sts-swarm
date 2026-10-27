from spire_rl.encoding.entity_encoder import mechanic_tokens
import math

from spire_rl.game import (Effect, EffectType, EndTurn, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.powers import METALLICIZE_2, POWERS
from spire_rl.game.engine import _resolve


def test_metallicize_2_power_grants_block_each_end_turn():
    assert POWERS[METALLICIZE_2.key] is METALLICIZE_2
    state = new_game(deck=(), enemy_attack=2)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=METALLICIZE_2))
    assert state.player_metallicize == 1
    assert state.power_stacks[METALLICIZE_2.key] == 1
    next_turn = step(state, EndTurn())
    assert next_turn.player_hp == state.player_hp - 1
    following = step(next_turn, EndTurn())
    assert following.player_hp == state.player_hp - 2


def test_metallicize_2_power_encoder_exposes_block_generation():
    tokens = mechanic_tokens(METALLICIZE_2)
    assert any(token.effect_type == EffectType.GAIN_METALLICIZE
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(1) for token in tokens)


def test_metallicize_2_power_stacks_block_before_enemy_damage():
    state = new_game(deck=(), enemy_attack=3)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=METALLICIZE_2))
    assert state.player_metallicize == 2
    assert state.power_stacks[METALLICIZE_2.key] == 2
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (state.player_hp - 1, 0)
