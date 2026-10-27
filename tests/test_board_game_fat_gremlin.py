import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, FAT_GREMLIN


def test_fat_gremlin_solo_attack():
    assert ENEMIES[FAT_GREMLIN.key] is FAT_GREMLIN
    state = new_game(enemy=FAT_GREMLIN)
    assert (state.enemy_hp, state.enemy_attack) == (3, 1)
    assert step(state, EndTurn()).player_hp == 29


def test_fat_gremlin_repeats_area_attack_with_strength_and_encoded_target():
    assert FAT_GREMLIN.scripted_moves[0].effects[0].target == Target.ALL_PLAYERS
    state = new_game(deck=(), enemy=FAT_GREMLIN, player_hp=20)
    state.enemy_strength = 2
    first = step(state, EndTurn())
    assert (first.player_hp, first.enemy_attack) == (17, 3)
    second = step(first, EndTurn())
    assert second.player_hp == 14
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(FAT_GREMLIN))


def test_fat_gremlin_attack_respects_block_and_does_not_apply_weak():
    state = new_game(deck=(), enemy=FAT_GREMLIN)
    state.block = 1
    blocked = step(state, EndTurn())
    assert (blocked.player_hp, blocked.block, blocked.player_weak) == (30, 0, 0)
