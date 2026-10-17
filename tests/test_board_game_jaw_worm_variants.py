"""Jaw Worm difficulty and behavior arguments from the pinned registrations."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, JAW_WORM_VARIANTS
from spire_rl.game.content.board_game.enemies.jaw_worm import make_jaw_worm


def test_registered_jaw_worm_variants_match_source_hp_and_roll_pairs():
    assert [enemy.hp for enemy in JAW_WORM_VARIANTS] == [8, 10, 7, 10, 10, 10]
    assert all(ENEMIES[enemy.key] is enemy for enemy in JAW_WORM_VARIANTS)
    assert [[move.key for move in enemy.moves] for enemy in JAW_WORM_VARIANTS] == [
        ["bellow", "thrash", "chomp"],
        ["thrash", "chomp", "bellow"],
        ["thrash", "bellow", "chomp"],
        ["bellow", "thrash", "chomp"],
        ["thrash", "chomp", "bellow"],
        ["chomp", "bellow", "thrash"],
    ]
    with pytest.raises(ValueError, match="invalid Jaw Worm"):
        make_jaw_worm(2, "bad")


def test_jaw_worm_variants_resolve_source_damage_and_block():
    medium = new_game(deck=(), enemy=JAW_WORM_VARIANTS[1])
    medium.enemy_move_index = 0
    struck = step(medium, EndTurn())
    assert (struck.player_hp, struck.enemy_block) == (27, 1)
    paired = new_game(deck=(), enemy=JAW_WORM_VARIANTS[2])
    paired.enemy_move_index = 0
    assert step(paired, EndTurn()).player_hp == 28
    hard = new_game(deck=(), enemy=JAW_WORM_VARIANTS[3])
    hard.enemy_move_index = 0
    bellowed = step(hard, EndTurn())
    assert (bellowed.enemy_strength, bellowed.enemy_block) == (1, 3)
    tokens = mechanic_tokens(JAW_WORM_VARIANTS[3])
    assert any(token.kind == 6 and token.amount == math.log1p(10)
               for token in tokens)
