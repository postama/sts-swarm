import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import BLUE_SLAVER_VARIANTS, ENEMIES
from spire_rl.game.definitions import EffectType, Target


def test_blue_slaver_encounter_patterns():
    assert [tuple(move.key for move in enemy.moves) for enemy in BLUE_SLAVER_VARIANTS] == [
        ("rake_weak", "sweep_2", "stab_2_dazed"),
        ("rake_weak", "sweep_3", "stab_3_dazed"),
    ]
    for enemy in BLUE_SLAVER_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert enemy.hp == 10
        assert [move.rolls for move in enemy.moves] == [(1, 2), (3, 4), (5, 6)]


def test_blue_slaver_rake_and_stab_effect_order():
    state = new_game(enemy=BLUE_SLAVER_VARIANTS[0])
    state.enemy_move_index = 0
    raked = step(state, EndTurn())
    assert (raked.player_hp, raked.player_weak) == (28, 1)
    raked.enemy_move_index = 2
    stabbed = step(raked, EndTurn())
    assert stabbed.player_hp == 26
    assert "BGDazed" in stabbed.hand
    tokens = mechanic_tokens(BLUE_SLAVER_VARIANTS[0])
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER for token in tokens)


@pytest.mark.parametrize("variant,stab_damage", (
    (BLUE_SLAVER_VARIANTS[0], 2), (BLUE_SLAVER_VARIANTS[1], 3),
))
def test_blue_slaver_stab_variants_add_dazed_after_damage(variant, stab_damage):
    state = new_game(enemy=variant, enemy_attack=0)
    state.enemy_move_index = 2
    state.block = 1
    stabbed = step(state, EndTurn())
    assert stabbed.player_hp == state.player_hp - (stab_damage - 1)
    assert "BGDazed" in stabbed.hand
    assert [effect.type for effect in variant.moves[2].effects] == [
        EffectType.DEAL_DAMAGE, EffectType.ADD_TO_DRAW_TOP,
    ]


def test_blue_slaver_rake_applies_weak_even_when_block_absorbs_hit():
    state = new_game(enemy=BLUE_SLAVER_VARIANTS[0], enemy_attack=0)
    state.enemy_move_index = 0
    state.block = 2
    raked = step(state, EndTurn())
    assert raked.player_hp == state.player_hp
    assert raked.player_weak == 1
