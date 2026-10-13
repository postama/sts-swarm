import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


def test_uncapped_strength_exceeds_normal_player_and_enemy_caps():
    card = CardDefinition("uncapped_strength_fixture", 0, (
        Effect(EffectType.GAIN_STRENGTH, 4, Target.SELF),
        Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF,
               ignore_strength_cap=True),
        Effect(EffectType.GAIN_STRENGTH, 4, Target.ENEMY),
        Effect(EffectType.GAIN_STRENGTH, 2, Target.ENEMY,
               ignore_strength_cap=True),
    ))
    state = new_game(deck=(), cards={card.key: card})
    state.hand = [card.key]
    state.player_strength = 7
    state.enemy_strength = 7
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.enemy_strength) == (10, 10)
    uncapped = [token for token in mechanic_tokens(card) if token.kind == 123]
    assert {token.resource for token in uncapped} == {
        Resource.PLAYER_STRENGTH, Resource.ENEMY_STRENGTH}
    assert SemanticEntityEncoder()(card).shape == (64,)


def test_uncapped_strength_flag_requires_strength_gain():
    with pytest.raises(ValueError):
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               ignore_strength_cap=True)
