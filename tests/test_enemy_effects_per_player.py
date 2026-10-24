"""Player-count scaling is shared by enemy Block and healing."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, Resource,
                           Target, new_game)
from spire_rl.game.definitions import ScriptedEnemyMove
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("kind,amount,expected", (
    (EffectType.GAIN_BLOCK, 5, (10, 5)),
    (EffectType.HEAL, 4, (14, 0)),
))
def test_enemy_resource_effect_scales_by_player_count(kind, amount, expected):
    enemy = EnemyDefinition("target", 20, 0)
    state = new_game(deck=(), enemy=enemy)
    state.enemy_hp = 10
    effect = Effect(kind, 0, Target.ENEMY,
                    scaling_resource=Resource.PLAYERS_IN_COMBAT,
                    bonus_per_resource_unit=amount)
    _resolve(state, effect)
    assert (state.enemy_hp, state.enemy_block) == expected
    tokens = mechanic_tokens(EnemyDefinition("source", 20, 0, scripted_moves=(
        ScriptedEnemyMove("per_player", (effect,)),
    )))
    assert any(token.resource == Resource.PLAYERS_IN_COMBAT
               and token.amount == math.log1p(amount) for token in tokens)


def test_player_count_scaling_requires_enemy_block_or_healing():
    with pytest.raises(ValueError, match="resource scaling"):
        Effect(EffectType.GAIN_BLOCK, 0, Target.SELF,
               scaling_resource=Resource.PLAYERS_IN_COMBAT,
               bonus_per_resource_unit=5)


def test_first_defeat_can_recover_with_resource_scaled_healing():
    heal = Effect(EffectType.HEAL, 0, Target.ENEMY,
                  scaling_resource=Resource.PLAYERS_IN_COMBAT,
                  bonus_per_resource_unit=4)
    enemy = EnemyDefinition("reviving_enemy", 10, 0,
                            scripted_moves=(ScriptedEnemyMove("wait", ()),),
                            on_first_defeat_effects=(heal,),
                            on_first_defeat_next_move_index=0)
    state = new_game(deck=(), enemy=enemy)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_first_defeat_used) == (4, True)
