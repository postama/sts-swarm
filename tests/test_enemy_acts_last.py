"""A move marked acts last changes multi-enemy action order."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.definitions import EnemyMove, ScriptedEnemyMove


def test_die_move_acts_last_after_a_later_enemy_and_encodes_order():
    debuffer = EnemyDefinition("last_debuffer", 5, 0, moves=(
        EnemyMove("vulnerable", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
        ), acts_last=True),
    ))
    attacker = EnemyDefinition("first_attacker", 5, 2)
    state = new_game(deck=(), enemies=(debuffer, attacker))

    after = step(state, EndTurn())

    assert (after.player_hp, after.player_vulnerable) == (28, 1)
    assert any(token.kind == 296 for token in mechanic_tokens(debuffer))
    assert not any(token.kind == 296 for token in mechanic_tokens(attacker))


def test_scripted_move_can_act_last_without_changing_other_moves():
    enemy = EnemyDefinition("scripted_debuffer", 5, 0, scripted_moves=(
        ScriptedEnemyMove("last", (
            Effect(EffectType.APPLY_VULNERABLE, 1, Target.PLAYER),
        ), acts_last=True),
        ScriptedEnemyMove("normal", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        )),
    ))
    state = new_game(deck=(), enemies=(enemy,
                                     EnemyDefinition("scripted_ally", 5, 2)))
    after = step(state, EndTurn())
    assert (after.player_hp, after.player_vulnerable) == (28, 1)
    assert sum(token.kind == 296 for token in mechanic_tokens(enemy)) == 1
