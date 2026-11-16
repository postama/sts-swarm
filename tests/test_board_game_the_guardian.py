"""Pinned source: BGTheGuardian.java and BGModeShiftPower.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Resource, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, THE_GUARDIAN_VARIANTS
from spire_rl.game.content.board_game.enemies.the_guardian import make_the_guardian
from spire_rl.game.content.board_game.powers import MODE_SHIFT
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,block,bash,roll", (
    (0, 5, 6, 2), (10, 6, 7, 3),
))
def test_guardian_source_values_and_moves(ascension, block, bash, roll):
    enemy = make_the_guardian(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == 40
    assert [move.key for move in enemy.scripted_moves] == [
        "whirlwind_charge", "fierce_bash", "close_up", "roll_attack",
        "twin_smash",
    ]
    assert enemy.scripted_moves[0].effects[1].amount == 0
    assert enemy.scripted_moves[0].effects[1].scaling_resource == Resource.PLAYERS_IN_COMBAT
    assert enemy.scripted_moves[0].effects[1].bonus_per_resource_unit == block
    assert enemy.scripted_moves[1].effects[0].amount == bash
    assert enemy.scripted_moves[3].effects[0].amount == roll
    assert enemy.scripted_moves[4].effects[2].amount == 4
    assert all(effect.target == Target.ALL_PLAYERS
               for move in enemy.scripted_moves for effect in move.effects
               if effect.type == EffectType.DEAL_DAMAGE)
    assert enemy.on_block_broken_next_move_index == 2
    assert enemy.on_block_broken_required_power is MODE_SHIFT


def test_guardian_attacks_and_charges_until_block_breaks():
    state = new_game(deck=(), enemy=THE_GUARDIAN_VARIANTS[0],
                     player_hp=100)
    assert state.enemy_power_stacks[MODE_SHIFT.key] == 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_block, state.enemy_move_index) == (98, 5, 1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY), attack=True)
    assert (state.enemy_hp, state.enemy_block, state.enemy_move_index) == (40, 1, 1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY), attack=True)
    assert (state.enemy_hp, state.enemy_block, state.enemy_move_index) == (40, 0, 2)
    assert MODE_SHIFT.key not in state.enemy_power_stacks
    clone = state.clone()
    assert clone.enemy_forced_move_index == 2


def test_guardian_overkill_breaks_block_and_switches_intent():
    state = step(new_game(deck=(), enemy=THE_GUARDIAN_VARIANTS[0],
                          player_hp=100), EndTurn())
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 7, Target.ENEMY), attack=True)
    assert (state.enemy_hp, state.enemy_block) == (38, 0)
    assert state.enemy_move_index == state.enemy_forced_move_index == 2
    assert MODE_SHIFT.key not in state.enemy_power_stacks


def test_guardian_unbroken_block_keeps_offensive_cycle():
    state = new_game(deck=(), enemy=THE_GUARDIAN_VARIANTS[0], player_hp=100)
    state = step(step(state, EndTurn()), EndTurn())
    assert (state.player_hp, state.enemy_move_index, state.enemy_block) == (92, 0, 0)
    assert state.enemy_power_stacks[MODE_SHIFT.key] == 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_move_index, state.enemy_block) == (90, 1, 5)


def test_guardian_defensive_cycle_reflects_then_restores_mode():
    state = step(new_game(deck=(), enemy=THE_GUARDIAN_VARIANTS[0],
                          player_hp=100), EndTurn())
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY), attack=True)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 3
    assert state.enemy_attack == 2
    assert state.enemy_power_stacks["Sharp Hide"] == 1
    assert state.enemy_block == 0  # source's defensive Block action is commented out
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY), attack=True)
    assert (state.enemy_hp, state.player_hp) == (39, 97)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_move_index) == (95, 4)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength, state.enemy_move_index) == (91, 1, 0)
    assert state.enemy_power_stacks[MODE_SHIFT.key] == 1
    assert "Sharp Hide" not in state.enemy_power_stacks
    assert state.enemy_attack == 3


def test_guardian_twin_smash_clears_block_before_attack():
    state = step(new_game(deck=(), enemy=THE_GUARDIAN_VARIANTS[0],
                          player_hp=100), EndTurn())
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    state = step(step(state, EndTurn()), EndTurn())
    state.enemy_block = 8
    state = step(state, EndTurn())
    assert state.enemy_block == 0
    assert state.enemy_power_stacks[MODE_SHIFT.key] == 1


def test_guardian_model_inputs_include_block_break_and_strength():
    tokens = mechanic_tokens(THE_GUARDIAN_VARIANTS[1])
    assert any(token.kind == 177 and token.trigger == Trigger.ENEMY_BLOCK_BROKEN
               and token.resource == Resource.ENEMY_BLOCK for token in tokens)
    assert any(token.kind == 175 and token.amount == math.log1p(3)
               and token.trigger == Trigger.ENEMY_BLOCK_BROKEN for token in tokens)
    assert any(token.effect_type == EffectType.CLEAR_BLOCK
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.resource == Resource.PLAYERS_IN_COMBAT
               and token.amount == math.log1p(6) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(THE_GUARDIAN_VARIANTS[1]).shape == (64,)


def test_guardian_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_the_guardian(21)
