"""Thievery carries the amount stolen if its owner escapes."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Target, new_game
from spire_rl.game.content.board_game.powers import POWERS, THIEVERY
from spire_rl.game.engine import _resolve


def test_source_thievery_loses_two_gold_only_on_escape():
    assert POWERS[THIEVERY.key] is THIEVERY
    state = new_game(deck=(), player_gold=5)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=THIEVERY))
    assert state.player_gold == 5
    _resolve(state, Effect(EffectType.ESCAPE, 0, Target.ENEMY))
    assert (state.player_gold, state.winner) == (3, "escaped")


def test_source_thievery_encodes_gold_loss_on_escape():
    assert THIEVERY.escape_gold_loss_per_stack == 1
    assert any(token.kind == 137 for token in mechanic_tokens(THIEVERY))
    assert SemanticEntityEncoder()(THIEVERY).shape == (64,)


def test_thievery_stacks_belong_to_the_escaping_enemy():
    state = new_game(deck=(), player_gold=5, enemies=(
        EnemyDefinition("thief", 5, 0), EnemyDefinition("other", 5, 0)))
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
                           power=THIEVERY))
    state.switch_enemy(1)
    _resolve(state, Effect(EffectType.ESCAPE, 0, Target.ENEMY))
    assert state.player_gold == 5
    state.switch_enemy(0)
    _resolve(state, Effect(EffectType.ESCAPE, 0, Target.ENEMY))
    assert state.player_gold == 3
