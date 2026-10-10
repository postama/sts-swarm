import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)


RETAIN = CardDefinition("temporary-block-retention-test", 0, (
    Effect(EffectType.GAIN_BLOCK_RETENTION, 1, Target.SELF),
))


def test_temporary_block_retention_preserves_leftover_block_once():
    state = new_game(deck=(), cards={RETAIN.key: RETAIN}, enemy_attack=0)
    state.block = 5
    state.hand = [RETAIN.key]
    applied = step(state, PlayCard(0))
    assert (applied.block, applied.block_retention_turns) == (5, 1)
    next_turn = step(applied, EndTurn())
    assert (next_turn.block, next_turn.block_retention_turns) == (5, 0)
    following = step(next_turn, EndTurn())
    assert (following.block, following.block_retention_turns) == (0, 0)
    assert state.block == 5


def test_temporary_retention_preserves_only_block_left_after_enemy_attack():
    state = new_game(deck=(), cards={RETAIN.key: RETAIN}, enemy_attack=2)
    state.block = 5
    state.hand = [RETAIN.key]
    next_turn = step(step(state, PlayCard(0)), EndTurn())
    assert next_turn.block == 3
    assert next_turn.player_hp == state.player_hp


def test_block_retention_is_typed_and_distinct_from_block_gain():
    tokens = mechanic_tokens(RETAIN)
    assert any(token.effect_type == EffectType.GAIN_BLOCK_RETENTION and
               token.resource == Resource.PLAYER_BLOCK and
               token.trigger == Trigger.TURN_START and
               token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(RETAIN).shape == (64,)


def test_block_retention_requires_positive_self_duration():
    with pytest.raises(ValueError, match="Block retention"):
        Effect(EffectType.GAIN_BLOCK_RETENTION, 0, Target.SELF)
