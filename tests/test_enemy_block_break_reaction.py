"""Enemy Block breaking can change the current intent and remove a mode marker."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Resource, Target, Trigger, new_game, step
from spire_rl.game.definitions import EnemyDefinition, PowerDefinition, ScriptedEnemyMove
from spire_rl.game.engine import _resolve


MODE = PowerDefinition("block-break-mode", (), max_stacks=1,
                       marks_block_break_mode_shift=True)
ENEMY = EnemyDefinition("block-break-enemy", 10, 0,
                        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                  Target.ENEMY, power=MODE),),
                        scripted_moves=(
                            ScriptedEnemyMove("gain", (Effect(
                                EffectType.GAIN_BLOCK, 5, Target.ENEMY),)),
                            ScriptedEnemyMove("attack", (Effect(
                                EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
                            ScriptedEnemyMove("defend", ()),
                        ),
                        on_block_broken_required_power=MODE,
                        on_block_broken_effects=(Effect(
                            EffectType.REMOVE_POWER, 0, Target.ENEMY,
                            power=MODE),),
                        on_block_broken_next_move_index=2)


def test_block_break_changes_intent_once_without_losing_hp_on_exact_break():
    state = step(new_game(deck=(), enemy=ENEMY), EndTurn())
    assert (state.enemy_block, state.enemy_move_index) == (5, 1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.enemy_move_index) == (2, 10, 1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.enemy_move_index) == (0, 10, 2)
    assert MODE.key not in state.enemy_power_stacks
    clone = state.clone()
    assert clone.enemy_forced_move_index == 2
    state.enemy_block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    assert state.enemy_move_index == 2


def test_overflow_break_loses_hp_and_exposes_semantic_trigger():
    state = step(new_game(deck=(), enemy=ENEMY), EndTurn())
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 7, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.enemy_move_index) == (0, 8, 2)
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 177 and token.trigger == Trigger.ENEMY_BLOCK_BROKEN
               and token.resource == Resource.ENEMY_BLOCK for token in tokens)
    assert any(token.kind == 175 and token.amount == math.log1p(3)
               and token.trigger == Trigger.ENEMY_BLOCK_BROKEN for token in tokens)
    assert any(token.kind == 178 and token.resource == Resource.ENEMY_BLOCK
               for token in mechanic_tokens(MODE))
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)


def test_remove_all_block_fires_the_same_break_reaction_before_damage():
    state = step(new_game(deck=(), enemy=ENEMY), EndTurn())
    _resolve(state, Effect(EffectType.REMOVE_BLOCK, 0, Target.ENEMY))
    assert (state.enemy_block, state.enemy_hp, state.enemy_move_index) == (0, 10, 2)
    assert MODE.key not in state.enemy_power_stacks
    assert state.enemy_forced_move_index == 2


def test_block_break_reaction_validates_move_and_condition():
    with pytest.raises(ValueError, match="Block-break move"):
        EnemyDefinition("invalid", 10, 0, on_block_broken_next_move_index=0)
    with pytest.raises(ValueError, match="Block-break condition"):
        EnemyDefinition("invalid", 10, 0, on_block_broken_required_power=MODE)
