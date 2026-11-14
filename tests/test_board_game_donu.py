"""Pinned source: monsters/bgbeyond/BGDonu.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.content.board_game.enemies import DONU_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.donu import make_donu
from spire_rl.game.definitions import EffectType


def test_donu_source_values_and_scripted_moves():
    assert {enemy.key for enemy in DONU_VARIANTS} <= ENEMIES.keys()
    assert [(enemy.key, enemy.hp) for enemy in DONU_VARIANTS] == [
        ("BGDonu", 50), ("BGDonu_a10", 55),
    ]
    assert [move.key for move in DONU_VARIANTS[0].scripted_moves] == [
        "circle_of_protection", "beam",
    ]
    with pytest.raises(ValueError, match="ascension"):
        make_donu(21)


def test_donu_strengthens_both_enemies_then_hits_twice():
    state = new_game(deck=(), enemies=(DONU_VARIANTS[0],
                                       EnemyDefinition("test_ally", 10, 0)),
                     player_hp=30)
    buffed = step(state, EndTurn())
    assert buffed.enemy_strength == 1
    buffed.switch_enemy(1)
    assert buffed.enemy_strength == 1
    buffed.switch_enemy(0)
    struck = step(buffed, EndTurn())
    assert struck.player_hp == 20  # Donu's two 4-damage hits; ally hits once each round.
    assert struck.enemy_move_index == 0
    solo = new_game(deck=(), enemy=DONU_VARIANTS[0], player_hp=30)
    solo = step(solo, EndTurn())
    assert step(solo, EndTurn()).player_hp == 22


def test_donu_strengthened_beam_resolves_two_hits_against_vulnerable_and_block():
    state = new_game(deck=(), enemy=DONU_VARIANTS[1], player_hp=30)
    buffed = step(state, EndTurn())
    assert buffed.enemy_strength == 1
    buffed.player_vulnerable = 1
    buffed.block = 3

    beamed = step(buffed, EndTurn())
    assert (beamed.player_hp, beamed.player_vulnerable, beamed.block) == (
        21, 0, 0)
    assert beamed.enemy_move_index == 0


def test_donu_model_input_preserves_strength_target_and_two_hits():
    tokens = mechanic_tokens(DONU_VARIANTS[0])
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ALL_ENEMIES
               and token.amount == math.log1p(1) for token in tokens)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.amount == math.log1p(3) for token in tokens) == 2
