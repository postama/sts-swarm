"""Persistent summon slots refill the same chosen enemy type after defeat."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Target, new_game
from spire_rl.game.engine import _resolve


OPTIONS = (EnemyDefinition("first", 3, 0), EnemyDefinition("second", 4, 0))
SLOTS = Effect(EffectType.SUMMON_ENEMY, 2, Target.SELF,
               enemy_options=OPTIONS, summon_slot_group="guards")


def test_summon_slots_choose_without_replacement_and_refill_same_type():
    state = new_game(seed=1, deck=(), enemy=EnemyDefinition("source", 10, 0))
    _resolve(state, SLOTS)
    assert len(state.enemy_members) == 3
    assert {member.definition.key for member in state.enemy_members[1:]} == {
        "first", "second"}
    assert [(member.summon_slot_group, member.summon_slot)
            for member in state.enemy_members[1:]] == [("guards", 0), ("guards", 1)]
    clone = state.clone()
    state.switch_enemy(1)
    defeated_type = state.enemy_definition.key
    state.enemy_hp = 0
    state.switch_enemy(0)
    _resolve(state, SLOTS)
    assert len(state.enemy_members) == 4
    assert state.enemy_members[3].definition.key == defeated_type
    assert state.enemy_members[3].summon_slot == 0
    _resolve(state, SLOTS)
    assert len(state.enemy_members) == 4
    assert len(clone.enemy_members) == 3
    assert clone.summon_slot_choices == state.summon_slot_choices


def test_summon_slot_capacity_and_model_marker():
    with pytest.raises(ValueError, match="summon requires"):
        Effect(EffectType.SUMMON_ENEMY, 3, Target.SELF,
               enemy_options=OPTIONS, summon_slot_group="guards")
    from spire_rl.game.definitions import EnemyMove
    source = EnemyDefinition("source", 10, 0, moves=(
        EnemyMove("rally", (1, 2, 3, 4, 5, 6), (SLOTS,)),
    ))
    assert any(token.kind == 170 and token.amount == math.log1p(2)
               for token in mechanic_tokens(source))
