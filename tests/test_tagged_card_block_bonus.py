"""Tagged card Block bonuses are separate from Dexterity and damage bonuses."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, CardTag, Effect, EffectType,
                           PlayCard, PowerDefinition, Resource, Target, new_game, step)
from spire_rl.game.engine import _resolve


BONUS = PowerDefinition("test-tagged-block-bonus", (
    Effect(EffectType.GAIN_CARD_BLOCK_BONUS, 2, Target.SELF,
           required_card_tag=CardTag.STARTER_DEFEND),
))
DEFEND = CardDefinition("test-tagged-defend", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    tags=(CardTag.STARTER_DEFEND,), card_kind=CardKind.SKILL)
OTHER = CardDefinition("test-untagged-block", 0, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), card_kind=CardKind.SKILL)


def test_tagged_bonus_only_affects_matching_card_and_survives_clone():
    state = new_game(deck=(), cards={DEFEND.key: DEFEND, OTHER.key: OTHER})
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BONUS))
    state.hand = [DEFEND.key, OTHER.key]
    first = step(state, PlayCard(0))
    assert (first.block, first.card_block_bonuses[CardTag.STARTER_DEFEND]) == (3, 2)
    second = step(first.clone(), PlayCard(0))
    assert second.block == 4
    assert state.block == 0


def test_tagged_block_bonus_is_encoded_and_validated():
    tokens = mechanic_tokens(BONUS)
    assert any(token.effect_type == EffectType.GAIN_CARD_BLOCK_BONUS
               and token.card_tag == CardTag.STARTER_DEFEND
               and token.resource == Resource.PLAYER_BLOCK for token in tokens)
    assert SemanticEntityEncoder()(BONUS).shape == (64,)
    with pytest.raises(ValueError, match="card tag"):
        Effect(EffectType.GAIN_CARD_BLOCK_BONUS, 1, Target.SELF)
    with pytest.raises(ValueError, match="target self"):
        Effect(EffectType.GAIN_CARD_BLOCK_BONUS, 1, Target.ENEMY,
               required_card_tag=CardTag.STARTER_DEFEND)
