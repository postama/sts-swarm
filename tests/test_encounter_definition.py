"""Named encounters expose their full enemy roster and reward mechanics."""

import math

import pytest

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EncounterDefinition, EncounterRewardDefinition,
                           EnemyDefinition, EffectType, Resource, RoomKind,
                           begin_combat, enter_room, finish_combat, new_run)


def test_encounter_tokens_keep_member_count_rows_and_rewards():
    first = EnemyDefinition("first", 3, 1)
    second = EnemyDefinition("second", 5, 2)
    encounter = EncounterDefinition(
        "group", (first, second), (0, 1),
        EncounterRewardDefinition("group", gold=2, relic=True))
    tokens = mechanic_tokens(encounter)
    assert any(token.entity_type == 8 for token in tokens)
    assert any(token.resource == Resource.LIVING_ENEMIES
               and token.amount == pytest.approx(math.log1p(2))
               for token in tokens)
    assert [token.amount for token in tokens if token.kind == 186] == [
        math.log1p(0), math.log1p(1)]
    assert sum(token.entity_type == 3 for token in tokens) == 2
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in tokens)
    renamed = EncounterDefinition("renamed", (first, second), (0, 1),
                                   EncounterRewardDefinition("renamed", gold=2,
                                                             relic=True))
    assert mechanic_tokens(renamed) == tokens
    assert SemanticEntityEncoder()(encounter).shape == (64,)


def test_encounter_requires_valid_rows_and_reward_definition():
    enemy = EnemyDefinition("enemy", 3, 1)
    with pytest.raises(ValueError, match="invalid encounter"):
        EncounterDefinition("group", (enemy,), ())
    with pytest.raises(ValueError, match="invalid encounter"):
        EncounterDefinition("group", (enemy,), (-1,))
    with pytest.raises(ValueError, match="invalid encounter"):
        EncounterDefinition("group", (enemy,), (0,), "not a reward")


def test_named_encounter_starts_group_and_resolves_its_reward():
    enemy = EnemyDefinition("member", 3, 0)
    encounter = EncounterDefinition(
        "named group", (enemy, enemy), (0, 1),
        EncounterRewardDefinition("reward alias", gold=2))
    run = enter_room(new_run((), {}, player_hp=10), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert combat.encounter_reward_key == encounter.key
    assert [member.row for member in combat.enemy_members] == [0, 1]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
