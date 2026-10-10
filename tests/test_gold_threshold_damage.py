import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


ATTACK = CardDefinition("gold-threshold-test", 0, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
           min_player_gold=10, bonus_if_player_gold=3),
))


@pytest.mark.parametrize("gold,damage", ((0, 4), (9, 4), (10, 7), (20, 7)))
def test_gold_threshold_changes_damage_without_spending_gold(gold, damage):
    state = new_game(deck=(), cards={ATTACK.key: ATTACK},
                     enemy_attack=0, player_gold=gold)
    state.hand = [ATTACK.key]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_gold) == (state.enemy_hp - damage, gold)
    assert state.player_gold == gold


def test_gold_threshold_is_typed_and_numerically_encoded():
    tokens = mechanic_tokens(ATTACK)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and
               token.resource == Resource.PLAYER_GOLD and
               token.min_player_gold == math.log1p(10) and
               token.bonus_if_player_gold == math.log1p(3) for token in tokens)
    assert SemanticEntityEncoder()(ATTACK).shape == (64,)


def test_gold_threshold_rejects_incomplete_or_invalid_values():
    with pytest.raises(ValueError, match="Gold damage bonus"):
        Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
               min_player_gold=10)
    with pytest.raises(ValueError, match="Gold damage bonus"):
        Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
               bonus_if_player_gold=3)
    with pytest.raises(ValueError, match="Gold damage bonus"):
        Effect(EffectType.GAIN_BLOCK, 4, Target.SELF,
               min_player_gold=10, bonus_if_player_gold=3)
    with pytest.raises(ValueError, match="invalid initial game values"):
        new_game(deck=(), player_gold=-1)
