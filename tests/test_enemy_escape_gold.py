"""Enemy escape is a distinct outcome with capped gold loss."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PowerDefinition, Resource,
                           Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.definitions import EnemyDefinition, ScriptedEnemyMove


THIEF = PowerDefinition("test-escape-gold-loss", (), escape_gold_loss_per_stack=1)
ENEMY = EnemyDefinition("test-escaping-enemy", 10, 0,
                        prebattle_effects=(
                            Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
                                   power=THIEF),),
                        scripted_moves=(ScriptedEnemyMove("escape", (
                            Effect(EffectType.ESCAPE, 0, Target.ENEMY),)),))


@pytest.mark.parametrize("initial,remaining", ((5, 3), (1, 0)))
def test_escape_loses_gold_without_defeating_enemy(initial, remaining):
    state = new_game(deck=(), enemy=ENEMY, player_gold=initial)
    result = step(state, EndTurn())
    assert (result.player_gold, result.enemy_hp, result.enemy_escaped,
            result.winner, result.terminal) == (remaining, 10, True, "escaped", True)
    assert legal_actions(result) == ()
    assert result.clone().enemy_escaped
    assert state.player_gold == initial


def test_escape_rule_and_gold_loss_are_typed_for_encoder():
    with pytest.raises(ValueError, match="enemy escape"):
        Effect(EffectType.ESCAPE, 1, Target.ENEMY)
    assert any(token.effect_type == EffectType.ESCAPE
               for token in mechanic_tokens(ENEMY))
    assert any(token.kind == 137 and token.trigger == Trigger.ENEMY_ESCAPE
               and token.resource == Resource.PLAYER_GOLD
               for token in mechanic_tokens(THIEF))
    assert SemanticEntityEncoder()(ENEMY).shape == (64,)
