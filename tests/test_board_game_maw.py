import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, MAW_VARIANTS
from spire_rl.game.content.board_game.enemies.maw import make_maw


@pytest.mark.parametrize("ascension,hp_after_roar,slam_damage", (
    (0, 30, 8), (7, 28, 10),
))
def test_maw_roar_bite_strengthen_slam_and_bite_loop(ascension, hp_after_roar, slam_damage):
    state = new_game(deck=(), enemy=make_maw(ascension), player_hp=50)
    assert (state.enemy_hp, state.enemy_attack) == (28, 2 if ascension >= 7 else 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.player_vulnerable, state.enemy_attack) == (
        hp_after_roar + 20, 1, 4)
    state = step(state, EndTurn())
    assert (state.player_hp, state.player_vulnerable, state.enemy_attack) == (
        hp_after_roar + 14, 0, 0)
    state = step(state, EndTurn())
    assert (state.enemy_strength, state.enemy_attack) == (2, slam_damage)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_attack) == (
        hp_after_roar + 14 - slam_damage, 8)
    state = step(state, EndTurn())
    assert state.player_hp == hp_after_roar + 6 - slam_damage


def test_maw_variants_encode_vulnerable_multihit_strength_and_loop():
    assert {enemy.key for enemy in MAW_VARIANTS} == {"BGMaw", "BGMaw_a7"}
    for enemy in MAW_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 22 for token in tokens) == 4
        assert any(token.kind == 34 for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_VULNERABLE
                   and token.target == Target.PLAYER for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.ENEMY for token in tokens)


def test_maw_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_maw(-1)
