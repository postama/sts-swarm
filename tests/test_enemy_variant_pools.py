"""Encounter variants use a persistent run pool and visible mechanics tokens."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EncounterDefinition, EncounterRewardDefinition,
                           EnemyDefinition, EnemyVariantPoolDefinition,
                           begin_combat, finish_combat, new_run)


FIRST = EnemyDefinition("first", 3, 0)
SECOND = EnemyDefinition("second", 5, 0)
POOL = EnemyVariantPoolDefinition("test variants", (FIRST, SECOND))
ENCOUNTER = EncounterDefinition("test group", (FIRST,), (0,),
                                EncounterRewardDefinition("reward alias"), (POOL,))


def test_variant_pool_draws_without_replacement_across_run_combats():
    run = new_run((), {}, player_hp=10, monster_seed=31)
    seen = []
    for _ in range(3):
        combat = begin_combat(run, ENCOUNTER)
        seen.append(combat.enemy_definition.key)
        assert combat.clone().monster_variant_pools == combat.monster_variant_pools
        assert combat.clone().monster_rng_state == combat.monster_rng_state
        combat.enemy_hp = 0
        run = finish_combat(run, combat)
    assert set(seen[:2]) == {FIRST.key, SECOND.key}
    assert seen[2] in {FIRST.key, SECOND.key}
    assert len(run.monster_variant_pools[POOL.key]) == 1


def test_variant_options_and_probabilities_are_encoded_without_names():
    tokens = mechanic_tokens(ENCOUNTER)
    assert sum(token.kind == 189 and token.probability == 0.5
               for token in tokens) == 2
    assert any(token.kind == 188 and token.amount == math.log1p(2)
               for token in tokens)
    assert sum(token.entity_type == 3 for token in tokens) == 2
    renamed = EncounterDefinition("other", (FIRST,), (0,),
                                   EncounterRewardDefinition("other reward"),
                                   (EnemyVariantPoolDefinition("other pool",
                                                               (FIRST, SECOND)),))
    assert mechanic_tokens(renamed) == tokens


def test_variant_pool_placeholder_must_be_one_of_its_source_options():
    with pytest.raises(ValueError, match="invalid encounter"):
        EncounterDefinition("wrong", (SECOND,), (0,), variant_pools=(POOL,))


def test_two_slots_in_one_pool_draw_distinct_variants_and_encode_dependency():
    shared = EncounterDefinition("shared", (FIRST, FIRST), (0, 0),
                                 EncounterRewardDefinition("shared reward"),
                                 (POOL, POOL))
    run = new_run((), {}, player_hp=10, monster_seed=23)
    combat = begin_combat(run, shared)
    assert {member.definition.key for member in combat.enemy_members} == {
        FIRST.key, SECOND.key}
    assert combat.monster_variant_pools[POOL.key] == ()
    markers = [token for token in mechanic_tokens(shared) if token.kind == 188]
    assert len(markers) == 2
    assert {token.pool_group for token in markers} == {1}
    assert {token.pool_draws for token in markers} == {math.log1p(2)}

    separate = EncounterDefinition(
        "separate", (FIRST, FIRST), (0, 0),
        EncounterRewardDefinition("separate reward"),
        (POOL, EnemyVariantPoolDefinition("other pool", POOL.variants)))
    separate_markers = [token for token in mechanic_tokens(separate)
                        if token.kind == 188]
    assert [token.pool_group for token in separate_markers] == [1, 2]
    assert {token.pool_draws for token in separate_markers} == {math.log1p(1)}
