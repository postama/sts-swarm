"""Block clearing uses the same Block resource for cards and enemy moves."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target, new_game
from spire_rl.game.definitions import CardDefinition
from spire_rl.game.engine import _resolve


def test_clear_block_resolves_by_target_and_encodes_resource():
    state = new_game(deck=(), enemy=EnemyDefinition("enemy", 10, 0))
    state.block = 7
    state.enemy_block = 5
    clear_enemy = Effect(EffectType.CLEAR_BLOCK, 0, Target.ENEMY)
    clear_player = Effect(EffectType.CLEAR_BLOCK, 0, Target.PLAYER)
    _resolve(state, clear_enemy)
    assert (state.block, state.enemy_block) == (7, 0)
    state.enemy_block = 5
    _resolve(state, clear_player)
    assert (state.block, state.enemy_block) == (0, 5)
    assert any(token.effect_type == EffectType.CLEAR_BLOCK
               and token.resource == Resource.ENEMY_BLOCK
               for token in mechanic_tokens(CardDefinition("clear-enemy", 0,
                                                           (clear_enemy,))))
    assert any(token.effect_type == EffectType.CLEAR_BLOCK
               and token.resource == Resource.PLAYER_BLOCK
               for token in mechanic_tokens(CardDefinition("clear-player", 0,
                                                           (clear_player,))))


def test_clear_block_rejects_amount_and_noncombat_target():
    with pytest.raises(ValueError, match="Block clearing"):
        Effect(EffectType.CLEAR_BLOCK, 1, Target.ENEMY)
    with pytest.raises(ValueError, match="Block clearing"):
        Effect(EffectType.CLEAR_BLOCK, 0, Target.ALL_ENEMIES)
