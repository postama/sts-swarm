"""Pinned sources: monsters/bgbeyond/BGDeca.java and BGDonu.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import (DECA_VARIANTS, DONU,
                                                      ENEMIES)
from spire_rl.game.content.board_game.enemies.deca import make_deca
from spire_rl.game.definitions import EffectType


def test_deca_source_hp_status_counts_and_move_order():
    assert {enemy.key for enemy in DECA_VARIANTS} <= ENEMIES.keys()
    assert [(enemy.key, enemy.hp) for enemy in DECA_VARIANTS] == [
        ("BGDeca", 50), ("BGDeca_a10", 55),
    ]
    assert [move.key for move in DECA_VARIANTS[0].scripted_moves] == [
        "beam", "square_of_protection",
    ]
    assert DECA_VARIANTS[0].scripted_moves[1].effects[1].amount == 1
    assert DECA_VARIANTS[1].scripted_moves[1].effects[1].amount == 2
    with pytest.raises(ValueError, match="ascension"):
        make_deca(-1)


def test_deca_attacks_twice_then_adds_status_cards():
    state = new_game(deck=(), enemy=DECA_VARIANTS[0], player_hp=30)
    beamed = step(state, EndTurn())
    assert beamed.player_hp == 24
    disrupted = step(beamed, EndTurn())
    assert disrupted.player_hp == 24
    zones = disrupted.draw_pile + disrupted.hand + disrupted.discard_pile
    assert zones.count("BGSlimed") == 1
    assert zones.count("BGDazed") == 1


def test_ascended_deca_beam_consumes_vulnerable_then_adds_two_slimed():
    state = new_game(deck=(), enemy=DECA_VARIANTS[1], player_hp=30)
    state.player_vulnerable = 1
    state.block = 4
    beamed = step(state, EndTurn())
    assert (beamed.player_hp, beamed.player_vulnerable, beamed.block) == (
        25, 0, 0)

    disrupted = step(beamed, EndTurn())
    zones = disrupted.draw_pile + disrupted.hand + disrupted.discard_pile
    assert (zones.count("BGDazed"), zones.count("BGSlimed")) == (1, 2)


def test_deca_and_donu_act_in_source_encounter_order():
    state = new_game(deck=(), enemies=(DECA_VARIANTS[0], DONU), player_hp=30)
    first = step(state, EndTurn())
    assert first.player_hp == 24  # Deca attacks before Donu grants Strength.
    assert first.enemy_strength == 1
    second = step(first, EndTurn())
    assert second.player_hp == 16  # Donu attacks after Deca's status move.
    assert "BGSlimed" in (second.draw_pile + second.hand + second.discard_pile)


def test_deca_model_input_has_distinct_hit_and_status_quantities():
    tokens = mechanic_tokens(DECA_VARIANTS[1])
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.amount == math.log1p(3) for token in tokens) == 2
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DISCARD
               and token.target == Target.ALL_PLAYERS
               and token.amount == math.log1p(2) for token in tokens)
