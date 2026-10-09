import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


STATUS_STRIKE = CardDefinition("test_status_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
           bonus_per_enemy_weak=1, bonus_per_enemy_poison=1),
))


def test_enemy_weak_and_poison_stacks_increase_damage_before_block_and_vulnerable():
    state = new_game(deck=(), cards={STATUS_STRIKE.key: STATUS_STRIKE},
                     enemy_hp=30, enemy_attack=0)
    state.hand = [STATUS_STRIKE.key]
    state.enemy_weak = 2
    state.enemy_poison = 3
    state.enemy_vulnerable = 1
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block, result.enemy_vulnerable) == (15, 0, 0)
    assert (result.enemy_weak, result.enemy_poison) == (2, 3)


def test_enemy_status_scalars_are_typed_in_encoder():
    tokens = mechanic_tokens(STATUS_STRIKE)
    assert any(token.kind == 39 and token.resource == Resource.ENEMY_WEAK
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 39 and token.resource == Resource.ENEMY_POISON
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(STATUS_STRIKE).shape == (64,)
    with pytest.raises(ValueError, match="enemy status scaling"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_per_enemy_poison=1)
