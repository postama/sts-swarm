"""Pinned sources: BGAcidSlime_L.java, BGExordium.java, and BGSlimeBoss.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.enemies import (ACID_SLIME_LARGE_VARIANTS,
                                                      ENEMIES)
from spire_rl.game.content.board_game.enemies.acid_slime_large import (
    HARD_PATTERNS, make_large_acid_slime)


def test_large_slime_source_forms_and_ascension_values():
    assert {enemy.key for enemy in ACID_SLIME_LARGE_VARIANTS} <= ENEMIES.keys()
    normal, late = ACID_SLIME_LARGE_VARIANTS[:2]
    assert (normal.hp, late.hp) == (8, 9)
    assert [move.key for move in normal.scripted_moves] == [
        "splash", "dazed_tackle", "summon",
    ]
    for enemy in (normal, late):
        assert enemy.scripted_moves[0].effects[0].target == Target.ALL_PLAYERS
        assert enemy.scripted_moves[1].effects[0].target == Target.PLAYER
    assert {pattern for pattern in HARD_PATTERNS} == {"4SW", "SW4", "W4S"}
    assert all(enemy.hp == 12 for enemy in ACID_SLIME_LARGE_VARIANTS[2:])
    assert all(enemy.prebattle_effects[0].type == EffectType.GAIN_STRENGTH
               for enemy in ACID_SLIME_LARGE_VARIANTS[3::2])
    with pytest.raises(ValueError, match="unsupported"):
        make_large_acid_slime(hard=True, pattern="4XD")


def test_normal_large_slime_splashes_dazes_then_summons_a_medium_slime():
    state = new_game(seed=2, deck=(), enemy=ACID_SLIME_LARGE_VARIANTS[0],
                     player_hp=30)
    splash = step(state, EndTurn())
    assert splash.player_hp == 29
    dazed = step(splash, EndTurn())
    assert dazed.player_hp == 25
    assert "BGDazed" in (dazed.hand + dazed.draw_pile + dazed.discard_pile)
    summoned = step(dazed, EndTurn())
    assert summoned.player_hp == 25
    assert len(summoned.living_enemy_indices()) == 2
    summoned.switch_enemy(1)
    assert summoned.enemy_hp == 5
    assert summoned.enemy_definition.key.startswith("BGAcidSlime_M_")
    assert summoned.enemy_summoner_index == 0


def test_hard_large_slime_roll_moves_and_strength_at_ascension_ten():
    state = new_game(deck=(), enemy=make_large_acid_slime(
        hard=True, pattern="4SW", ascension=10), player_hp=30)
    assert state.enemy_strength == 1
    from spire_rl.game.engine import _set_enemy_move_for_roll
    _set_enemy_move_for_roll(state, 1)
    tackled = step(state, EndTurn())
    assert tackled.player_hp == 25
    _set_enemy_move_for_roll(tackled, 3)
    slimed = step(tackled, EndTurn())
    assert slimed.player_hp == 21
    assert (slimed.hand + slimed.draw_pile + slimed.discard_pile).count("BGSlimed") == 2
    _set_enemy_move_for_roll(slimed, 5)
    weakened = step(slimed, EndTurn())
    assert weakened.player_weak == 2


def test_large_slime_model_input_includes_spawned_mechanics_and_counts():
    tokens = mechanic_tokens(ACID_SLIME_LARGE_VARIANTS[0])
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 167 and token.amount == math.log1p(4)
               for token in tokens)
    assert any(token.kind == 168 and token.amount == math.log1p(4)
               for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER
               and token.resource == Resource.DRAW_PILE_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert SemanticEntityEncoder()(ACID_SLIME_LARGE_VARIANTS[0]).shape == (64,)


def test_large_slime_splash_respects_player_block():
    state = new_game(deck=(), enemy=ACID_SLIME_LARGE_VARIANTS[0])
    state.block = 1
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (state.player_hp, 0)


def test_hard_large_slime_encodes_ascension_strength_and_weak():
    enemy = make_large_acid_slime(hard=True, pattern="SW4", ascension=10)
    tokens = mechanic_tokens(enemy)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.resource == Resource.PLAYER_WEAK
               and token.amount == math.log1p(2) for token in tokens)
