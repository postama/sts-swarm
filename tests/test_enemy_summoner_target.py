"""A summoned enemy can protect its own parent without affecting other allies."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _resolve, _set_enemy_move_for_roll


PROTECTOR = EnemyDefinition("protector", 5, 0, moves=(
    EnemyMove("protect_parent", (1, 2, 3, 4, 5, 6), (
        Effect(EffectType.GAIN_BLOCK, 3, Target.SUMMONER),
    )),
))


def test_summoned_enemy_blocks_only_its_living_summoner():
    source = EnemyDefinition("source", 10, 0)
    unrelated = EnemyDefinition("unrelated", 10, 0)
    state = new_game(deck=(), enemies=(source, unrelated))
    _resolve(state, Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                           enemy=PROTECTOR))
    state.switch_enemy(2)
    _set_enemy_move_for_roll(state, 1)
    state.switch_enemy(0)
    protected = step(state, EndTurn())
    assert protected.enemy_block == 3
    protected.switch_enemy(1)
    assert protected.enemy_block == 0
    protected.switch_enemy(2)
    assert protected.enemy_block == 0
    assert protected.enemy_summoner_index == 0


def test_summoner_target_fails_closed_when_parent_is_dead():
    state = new_game(deck=(), enemy=EnemyDefinition("source", 10, 0))
    _resolve(state, Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                           enemy=PROTECTOR))
    state.enemy_hp = 0
    state.switch_enemy(1)
    _resolve(state, PROTECTOR.moves[0].effects[0])
    state.switch_enemy(0)
    assert state.enemy_block == 0


def test_summoner_target_is_distinct_in_model_input():
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.SUMMONER
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(PROTECTOR))
    with pytest.raises(ValueError, match="summoner target"):
        Effect(EffectType.DEAL_DAMAGE, 3, Target.SUMMONER)
