import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition, Target,
                           new_game, step)
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove


ENEMY = EnemyDefinition("opening_then_die", hp=10, attack=0,
                        scripted_moves=(ScriptedEnemyMove("wait", ()),),
                        moves=(
                            EnemyMove("hit", (1, 2, 3), (
                                Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
                            )),
                            EnemyMove("defend", (4, 5, 6), (
                                Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),
                            )),
                        ))


def test_scripted_opening_switches_to_die_moves_after_first_turn():
    state = new_game(deck=(), enemy=ENEMY)
    assert (state.enemy_attack, state.enemy_move_index) == (0, 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_turns_taken,
            state.enemy_move_index) == (30, 1, 0 if state.enemy_roll <= 3 else 1)
    state.enemy_move_index = 0
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_turns_taken) == (28, 2)
    state.enemy_move_index = 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_block) == (28, 2)


def test_scripted_opening_and_die_phase_are_both_encoded():
    tokens = mechanic_tokens(ENEMY)
    assert any(token.kind == 22 for token in tokens)
    assert any(token.kind == 35 and token.amount > 0 for token in tokens)
    assert sum(token.kind == 4 and token.probability == 0.5 for token in tokens) == 2
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)


def test_scripted_opening_cannot_also_loop():
    with pytest.raises(ValueError, match="opening cannot loop"):
        EnemyDefinition("invalid", hp=10, attack=0, moves=ENEMY.moves,
                        scripted_moves=ENEMY.scripted_moves, scripted_loop_start=0)
