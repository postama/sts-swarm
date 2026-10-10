import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


CARD = CardDefinition("intent-block", 0, (
    Effect(EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY, 2, Target.SELF),
))


@pytest.mark.parametrize("move_effects,expected", (
    ((Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),), 0),
    ((Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),), 3),
    ((Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
      Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER)), 3),
))
def test_block_scales_with_attacking_enemies_not_attack_hits(move_effects, expected):
    enemy = EnemyDefinition("intent", 10, 0, scripted_moves=(
        ScriptedEnemyMove("move", move_effects),
    ))
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy=enemy)
    state.hand = [CARD.key]
    state.player_dexterity = 1
    assert step(state, PlayCard(0)).block == expected


def test_attacking_enemy_count_has_distinct_model_resource():
    token = next(token for token in mechanic_tokens(CARD) if token.effect_type)
    assert token.effect_type == EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY
    assert token.resource == Resource.ENEMIES_ATTACKING
    assert token.amount == math.log1p(2)
    with pytest.raises(ValueError, match="attacking-enemy Block"):
        Effect(EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY, 2, Target.ENEMY)
