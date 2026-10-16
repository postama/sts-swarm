"""Scripted intents may depend on living summons when the prior move ends."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove
from spire_rl.game.engine import _resolve


GUARD = EnemyDefinition("guard", hp=2, attack=0)
SUMMON = Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                enemy=GUARD, max_living_summons=1)
ENEMY = EnemyDefinition("commander", hp=20, attack=0, scripted_moves=(
    ScriptedEnemyMove("summon", (SUMMON,), next_move_index=1),
    ScriptedEnemyMove("check", (), next_if_summons_alive=2,
                      next_if_no_summons=0),
    ScriptedEnemyMove("attack", (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),),
                      next_move_index=0),
))


def test_scripted_transition_checks_living_summons_and_preserves_intent():
    state = new_game(deck=(), enemy=ENEMY)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 1
    assert len(state.living_enemy_indices()) == 2
    state = step(state, EndTurn())
    assert state.enemy_move_index == 2
    assert state.enemy_forced_move_index == 2
    clone = state.clone()
    assert clone.enemy_forced_move_index == 2
    state.switch_enemy(1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    state.switch_enemy(0)
    assert state.enemy_attack == 3  # intent was chosen while the guard lived
    state = step(state, EndTurn())
    assert state.player_hp == 27
    assert state.enemy_move_index == 0
    state = step(state, EndTurn())
    assert len(state.living_enemy_indices()) == 2


def test_no_living_summon_chooses_other_branch_and_is_encoded():
    state = new_game(deck=(), enemy=ENEMY)
    state = step(state, EndTurn())
    state.switch_enemy(1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY))
    state.switch_enemy(0)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 0
    assert state.enemy_attack == 0
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 172 and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 173 and token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 174 and token.amount == math.log1p(1) for token in tokens)


def test_scripted_transitions_validate_targets_and_branches():
    with pytest.raises(ValueError, match="scripted transition"):
        EnemyDefinition("bad", 1, 0, scripted_moves=(
            ScriptedEnemyMove("bad", (), next_move_index=1),))
    with pytest.raises(ValueError, match="both branches"):
        EnemyDefinition("bad", 1, 0, scripted_moves=(
            ScriptedEnemyMove("bad", (), next_if_summons_alive=0),))


def test_forced_scripted_transition_overrides_die_moves_after_opening():
    enemy = EnemyDefinition("hybrid", 10, 0,
                            moves=(EnemyMove("die", (1, 2, 3, 4, 5, 6),
                                             (Effect(EffectType.DEAL_DAMAGE, 9,
                                                     Target.PLAYER),)),),
                            scripted_moves=(ScriptedEnemyMove(
                                "repeat", (Effect(EffectType.DEAL_DAMAGE, 1,
                                                  Target.PLAYER),),
                                next_move_index=0),))
    state = new_game(deck=(), enemy=enemy)
    state = step(step(state, EndTurn()), EndTurn())
    assert state.player_hp == 28
    assert state.enemy_move_index == 0
    assert state.enemy_attack == 1
