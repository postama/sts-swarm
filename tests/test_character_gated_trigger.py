"""Character conditions are shared mechanics for combat triggers."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, RelicDefinition,
                           EnemyDefinition, Target, Trigger, TriggeredEffect,
                           begin_combat, new_game, new_run)


WATCHER_ONLY = RelicDefinition("watcher_only_test", (
    TriggeredEffect(Trigger.COMBAT_START, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), requires_character=BoardGameClass.WATCHER),
))


def test_character_gated_combat_trigger_uses_actual_player_character():
    for character, block in ((BoardGameClass.WATCHER, 2),
                             (BoardGameClass.SILENT, 0), (None, 0)):
        state = new_game(deck=(), relics=(WATCHER_ONLY,), character=character)
        assert state.block == block
        assert state.clone().character == character


def test_character_requirement_is_explicit_model_input():
    tokens = mechanic_tokens(WATCHER_ONLY)
    assert any(token.kind == 312
               and token.required_character == BoardGameClass.WATCHER
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(WATCHER_ONLY).shape == (16,)


def test_run_character_is_preserved_when_combat_begins():
    run = new_run((), {}, player_hp=10, relics=(WATCHER_ONLY,),
                  character=BoardGameClass.WATCHER)
    combat = begin_combat(run, EnemyDefinition("dummy", 10, 0))
    assert combat.character == BoardGameClass.WATCHER
    assert combat.block == 2


def test_invalid_character_condition_is_rejected():
    with pytest.raises(ValueError, match="character condition"):
        TriggeredEffect(Trigger.COMBAT_START, 1.0, (), requires_character=99)
