"""Encounter rows determine which living enemies a row effect can reach."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           Target, new_game)
from spire_rl.game.engine import _resolve


ROW_BLAST = CardDefinition("test_row_blast", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY_ROW),
))
ENEMIES = tuple(EnemyDefinition(f"row_enemy_{index}", 5, 0)
                for index in range(3))


def test_row_damage_reaches_only_living_members_in_source_row():
    state = new_game(deck=(), cards={ROW_BLAST.key: ROW_BLAST},
                     enemies=ENEMIES, enemy_rows=(0, 1, 0))
    _resolve(state, ROW_BLAST.effects[0])
    assert state.enemy_hp == 3
    state.switch_enemy(1)
    assert (state.enemy_hp, state.enemy_row) == (5, 1)
    state.switch_enemy(2)
    assert (state.enemy_hp, state.enemy_row) == (3, 0)


def test_enemy_rows_survive_clone_and_validate_inputs():
    state = new_game(deck=(), enemies=ENEMIES, enemy_rows=(0, 1, 0))
    clone = state.clone()
    clone.switch_enemy(1)
    assert clone.enemy_row == 1
    assert state.enemy_row == 0
    with pytest.raises(ValueError, match="enemy rows"):
        new_game(deck=(), enemies=ENEMIES, enemy_rows=(0, 1))
    with pytest.raises(ValueError, match="enemy rows"):
        new_game(deck=(), enemies=ENEMIES, enemy_rows=(0, -1, 0))


def test_row_target_is_explicit_in_model_input():
    tokens = mechanic_tokens(ROW_BLAST)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY_ROW
               and token.amount == math.log1p(2) for token in tokens)
    with pytest.raises(ValueError, match="enemy-row target"):
        Effect(EffectType.GAIN_ENERGY, 1, Target.ENEMY_ROW)


def test_row_poison_reaches_only_living_members_in_source_row():
    state = new_game(deck=(), enemies=ENEMIES, enemy_rows=(0, 1, 0))
    _resolve(state, Effect(EffectType.APPLY_POISON, 2, Target.ENEMY_ROW))
    assert [member.poison for member in state.enemy_members] == [2, 0, 2]
