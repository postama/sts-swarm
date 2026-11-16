"""Pinned source: BGChamp.java, including its scripted lethal phase change."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.enemies import CHAMP_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.champ import make_champ
from spire_rl.game.content.board_game.powers import CHAMP_PHASE2_WARNING
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,stance_damage,gloat_strength", (
    (0, 40, 5, 1), (10, 45, 6, 2),
))
def test_champ_source_values_and_phase_moves(
        ascension, hp, stance_damage, gloat_strength):
    enemy = make_champ(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == hp
    assert [move.key for move in enemy.scripted_moves] == [
        "heavy_slash", "face_slap", "defensive_stance", "anger",
        "execute", "gloat",
    ]
    assert enemy.scripted_moves[2].effects[0].amount == stance_damage
    assert enemy.scripted_moves[2].effects[1].amount == 3
    assert enemy.scripted_moves[5].effects[0].amount == gloat_strength
    assert enemy.on_first_defeat_effects[0].amount == 0
    assert enemy.on_first_defeat_effects[0].scaling_resource == Resource.PLAYERS_IN_COMBAT
    assert enemy.on_first_defeat_effects[0].bonus_per_resource_unit == 40
    assert all(effect.target == Target.ALL_PLAYERS
               for move in enemy.scripted_moves for effect in move.effects
               if effect.type in (EffectType.DEAL_DAMAGE, EffectType.APPLY_WEAK))
    assert enemy.on_first_defeat_next_move_index == 3


def test_champ_first_phase_damage_weak_strength_and_block():
    state = new_game(deck=(), enemy=CHAMP_VARIANTS[0], player_hp=100)
    assert state.enemy_power_stacks[CHAMP_PHASE2_WARNING.key] == 1
    assert state.enemy_attack == 4
    state = step(state, EndTurn())
    assert state.player_hp == 96
    assert state.enemy_move_index == 1
    state = step(state, EndTurn())
    assert state.player_weak == 1
    assert state.enemy_strength == 1
    assert state.enemy_move_index == 2
    state = step(state, EndTurn())
    assert state.player_hp == 90  # stance attack gains one from Strength
    assert state.enemy_block == 3
    assert state.enemy_move_index == 0


def test_champ_revives_on_first_defeat_then_executes_and_gloats():
    state = new_game(deck=(), enemy=CHAMP_VARIANTS[0], player_hp=100)
    state = step(step(step(state, EndTurn()), EndTurn()), EndTurn())
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 42, Target.ENEMY))
    assert state.enemy_hp == 1  # three Block absorbs damage before HP loss
    assert not state.enemy_first_defeat_used
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY))
    assert state.enemy_hp == 40
    assert state.enemy_first_defeat_used
    assert (state.enemy_move_index, state.enemy_attack) == (3, 0)
    assert CHAMP_PHASE2_WARNING.key not in state.enemy_power_stacks
    state.enemy_weak = 2
    state.enemy_vulnerable = 1
    state = step(state, EndTurn())
    assert (state.enemy_weak, state.enemy_vulnerable) == (0, 0)
    assert state.enemy_move_index == 4
    assert state.enemy_attack == 10  # two hits with phase-one Strength
    state = step(state, EndTurn())
    assert state.player_hp == 80
    assert state.enemy_move_index == 5
    state = step(state, EndTurn())
    assert state.enemy_strength == 2
    assert state.enemy_move_index == 4
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 40, Target.ENEMY))
    assert (state.enemy_hp, state.winner) == (0, "player")


def test_champ_execute_resolves_two_hits_against_block():
    state = new_game(deck=(), enemy=CHAMP_VARIANTS[0], player_hp=100)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 40, Target.ENEMY))
    state = step(state, EndTurn())  # Anger declares Execute.
    state.block = 6
    executed = step(state, EndTurn())
    assert (executed.player_hp, executed.block) == (98, 0)
    assert executed.enemy_move_index == 5


def test_champ_phase_transition_and_damage_are_model_inputs():
    tokens = mechanic_tokens(CHAMP_VARIANTS[1])
    assert any(token.kind == 175 and token.amount == math.log1p(4)
               for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.resource == Resource.PLAYERS_IN_COMBAT
               and token.amount == math.log1p(40) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ENEMY for token in tokens)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens) >= 4
    assert SemanticEntityEncoder()(CHAMP_VARIANTS[1]).shape == (64,)


def test_champ_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_champ(21)


def test_high_ascension_champ_rebirth_heals_printed_amount_below_max_hp():
    state = new_game(deck=(), enemy=CHAMP_VARIANTS[1], player_hp=100)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 45, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_max_hp) == (40, 45)
    assert (state.enemy_move_index, state.enemy_attack) == (3, 0)
