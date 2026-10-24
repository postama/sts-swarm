"""Summoned enemies join combat with independent state and model mechanics."""

import math
from dataclasses import replace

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


def test_summon_pool_draws_each_option_before_refilling_and_clones_pool():
    options = tuple(EnemyDefinition(f"option_{index}", 2, 0)
                    for index in range(3))
    summon = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                    enemy_options=options, summon_pool="test_pool")
    state = new_game(seed=7, deck=(), enemy=EnemyDefinition("source", 10, 0))
    _resolve(state, summon)
    clone = state.clone()
    for _ in range(2):
        _resolve(state, summon)
    keys = [member.definition.key for member in state.enemy_members[1:]]
    assert set(keys) == {option.key for option in options}
    assert state.summon_pools["test_pool"] == []
    assert len(clone.summon_pools["test_pool"]) == 2
    _resolve(state, summon)
    assert len(state.enemy_members) == 5
    assert len(state.summon_pools["test_pool"]) == 2
    assert any(token.kind == 168 and token.amount == math.log1p(3)
               for token in mechanic_tokens(EnemyDefinition("source", 10, 0,
                   moves=(EnemyMove("summon", (1, 2, 3, 4, 5, 6), (summon,)),))))


def test_default_encoder_retains_large_summoned_option_sets():
    options = tuple(replace(SUMMONED, key=f"variant_{index}")
                    for index in range(32))
    summon = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                    enemy_options=options)
    source = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("summon", (1, 2, 3, 4, 5, 6), (summon,)),
    ))
    assert 128 < len(mechanic_tokens(source)) <= 512
    assert SemanticEntityEncoder()(source).shape == (64,)


@pytest.mark.parametrize("slotted", (False, True))
def test_summon_applies_post_summon_effect_after_prebattle(slotted):
    child = EnemyDefinition("buffed_child", 3, 0, prebattle_effects=(
        Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
    ))
    summon = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                    enemy_options=(child,),
                    summon_slot_group="test_slots" if slotted else None,
                    on_summon_effects=(
                        Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY),
                    ))
    state = new_game(deck=(), enemy=EnemyDefinition("source", 10, 0))
    _resolve(state, summon)
    assert state.enemy_members[1].strength == 3
    assert state.enemy_strength == 0
    if slotted:
        _resolve(state, summon)
        assert len(state.enemy_members) == 2

    source = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("summon", (1, 2, 3, 4, 5, 6), (summon,)),
    ))
    tokens = mechanic_tokens(source)
    assert any(token.kind == 297 and token.target == Target.ENEMY
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY
               and token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder()(source).shape == (64,)


def test_post_summon_effects_are_only_valid_on_summons():
    with pytest.raises(ValueError, match="on-summon"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               on_summon_effects=(Effect(EffectType.GAIN_STRENGTH, 1,
                                         Target.ENEMY),))


def test_hidden_summoned_enemy_does_not_reveal_future_mechanics_to_encoder():
    hidden = EnemyDefinition("hidden_phase", 99, 0, moves=(
        EnemyMove("secret_hit", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.DEAL_DAMAGE, 17, Target.PLAYER),
        )),
    ))
    summon = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF, enemy=hidden,
                    hidden_summoned_enemy=True)
    source = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("reveal_later", (1, 2, 3, 4, 5, 6), (summon,)),
    ))
    tokens = mechanic_tokens(source)
    assert any(token.kind == 298 for token in tokens)
    assert not any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == math.log1p(17) for token in tokens)
    assert not any(token.amount == math.log1p(99) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == math.log1p(17)
               for token in mechanic_tokens(hidden))
    assert SemanticEntityEncoder()(source).shape == (64,)
    with pytest.raises(ValueError, match="hidden summoned enemy"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               hidden_summoned_enemy=True)
