"""Summoned enemies join combat with independent state and model mechanics."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.definitions import EnemyMove, Resource
from spire_rl.game.engine import _resolve


SUMMONED = EnemyDefinition("summoned", 3, 0, moves=(
    EnemyMove("hit", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
    )),
), prebattle_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),))
SUMMON = Effect(EffectType.SUMMON_ENEMY, 2, Target.SELF, enemy=SUMMONED,
                max_living_summons=2)


def test_summon_respects_live_cap_and_reuses_capacity_after_defeat():
    state = new_game(deck=(), enemy=EnemyDefinition("source", 10, 0),
                     player_hp=20)
    _resolve(state, SUMMON)
    assert len(state.enemy_members) == 3
    assert [member.summoner_index for member in state.enemy_members] == [None, 0, 0]
    state.switch_enemy(1)
    assert (state.enemy_hp, state.enemy_block) == (3, 1)
    state.switch_enemy(0)
    _resolve(state, SUMMON)
    assert len(state.enemy_members) == 3
    state.switch_enemy(1)
    state.enemy_hp = 0
    state.switch_enemy(0)
    _resolve(state, SUMMON)
    assert len(state.enemy_members) == 4
    state.switch_enemy(3)
    assert (state.enemy_hp, state.enemy_block, state.enemy_summoner_index) == (3, 1, 0)


def test_summon_does_not_act_in_its_birth_round_and_clones_independently():
    summoner = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("summon", (1, 2, 3, 4, 5, 6), (SUMMON,)),
    ))
    state = new_game(deck=(), enemy=summoner, player_hp=20)
    first = step(state, EndTurn())
    assert first.player_hp == 20
    assert len(first.living_enemy_indices()) == 3
    second = step(first, EndTurn())
    assert second.player_hp == 16
    assert len(state.living_enemy_indices()) == 1


def test_summon_model_input_includes_count_cap_and_summoned_behavior():
    summoner = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("summon", (1, 2, 3, 4, 5, 6), (SUMMON,)),
    ))
    tokens = mechanic_tokens(summoner)
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               and token.resource == Resource.LIVING_ENEMIES
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 167 and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder()(summoner).shape == (64,)
    with pytest.raises(ValueError, match="summon requires"):
        Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF)
