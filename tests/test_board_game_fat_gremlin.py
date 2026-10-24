from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import FAT_GREMLIN


def test_fat_gremlin_solo_attack():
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
               for token in mechanic_tokens(FAT_GREMLIN))
