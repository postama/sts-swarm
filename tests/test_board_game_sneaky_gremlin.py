import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.enemies import (ENEMIES, SNEAKY_GREMLIN,
                                                     SNEAKY_GREMLIN_LEADER)


def test_sneaky_gremlin_has_two_hp_and_attacks_for_two():
    assert ENEMIES[SNEAKY_GREMLIN.key] is SNEAKY_GREMLIN
    state = new_game(enemy=SNEAKY_GREMLIN)
    assert (state.enemy_hp, state.enemy_attack) == (2, 2)
    assert step(state, EndTurn()).player_hp == 28


def test_sneaky_gremlin_repeats_attack_and_block_absorbs_damage():
    state = new_game(deck=(), enemy=SNEAKY_GREMLIN)
    state.block = 2
    blocked = step(state, EndTurn())
    assert (blocked.player_hp, blocked.block, blocked.enemy_attack) == (30, 0, 2)
    first = step(blocked, EndTurn())
    second = step(first, EndTurn())
    assert (first.player_hp, second.player_hp) == (28, 26)
    assert state.player_hp == 30


def test_sneaky_gremlin_strength_and_model_inputs_preserve_damage_relation():
    state = new_game(deck=(), enemy=SNEAKY_GREMLIN)
    state.enemy_strength = 1
    result = step(state, EndTurn())
    assert result.player_hp == 27
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(SNEAKY_GREMLIN))
    assert ENEMIES[SNEAKY_GREMLIN_LEADER.key] is SNEAKY_GREMLIN_LEADER
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(SNEAKY_GREMLIN_LEADER))
