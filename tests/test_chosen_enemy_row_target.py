"""A chosen row affects its living enemies and is visible to the encoder."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType, EnemyDefinition,
                           PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


CHOSEN_ROW = Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW)
POWER = PowerDefinition("chosen-row-test", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (CHOSEN_ROW,)),
))


def test_chosen_row_only_damages_the_selected_row():
    enemies = tuple(EnemyDefinition(f"row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1))
    state.enemy_members[1].block = 1
    _resolve(state, CHOSEN_ROW)
    assert legal_actions(state) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(state, ChooseEnemyTarget(1))
    assert [member.hp for member in selected.enemy_members] == [5, 4, 3]
    assert [member.block for member in selected.enemy_members] == [0, 0, 0]


def test_chosen_row_target_has_typed_model_inputs():
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.resource == Resource.ENEMY_HP for token in tokens)
    assert any(token.kind == 300 and token.resource == Resource.ENEMY_ROW
               for token in tokens)
    assert SemanticEntityEncoder()(POWER).shape == (64,)


def test_chosen_row_rejects_player_block_effect():
    with pytest.raises(ValueError, match="chosen enemy-row"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.CHOSEN_ENEMY_ROW)


def test_chosen_row_poison_applies_to_every_living_enemy_in_selected_row():
    enemies = tuple(EnemyDefinition(f"row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), enemies=enemies, enemy_rows=(0, 1, 1))
    effect = Effect(EffectType.APPLY_POISON, 2, Target.CHOSEN_ENEMY_ROW)
    _resolve(state, effect)
    assert legal_actions(state) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(state, ChooseEnemyTarget(1))
    assert [member.poison for member in selected.enemy_members] == [0, 2, 2]
    tokens = mechanic_tokens(PowerDefinition("row-poison-test", (effect,)))
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY_ROW
               for token in tokens)
