import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, EnemyDefinition, Target, new_game, step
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
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert enemy.scripted_moves[0].acts_last
        assert any(token.kind == 296 for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.ENEMY for token in tokens)
    assert MAW_VARIANTS[1].scripted_moves[0].effects[0].target == Target.ALL_PLAYERS


def test_maw_bites_are_separate_hits_against_vulnerable_and_block():
    state = new_game(deck=(), enemy=make_maw(), player_hp=30)
    after_roar = step(state, EndTurn())
    assert after_roar.player_vulnerable == 1
    after_roar.block = 3

    after_bites = step(after_roar, EndTurn())
    assert after_bites.player_hp == 27
    assert after_bites.block == 0


@pytest.mark.parametrize("ascension,expected_hp", ((0, 28), (7, 26)))
def test_maw_roar_acts_after_ally_attack(ascension, expected_hp):
    state = new_game(deck=(), enemies=(make_maw(ascension),
                                     EnemyDefinition("maw_ally", 5, 2)))
    after = step(state, EndTurn())
    assert (after.player_hp, after.player_vulnerable) == (expected_hp, 1)


def test_maw_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_maw(-1)
