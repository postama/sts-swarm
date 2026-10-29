import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.orbs import LIGHTNING


def test_effect_checks_filled_orbs_at_resolution_time():
    channel = Effect(EffectType.CHANNEL_ORB, 3, Target.SELF, orb=LIGHTNING)
    conditional = Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=3)
    before = CardDefinition("before", 0, (conditional, channel))
    after = CardDefinition("after", 0, (channel, conditional))
    for card, expected in ((before, 3), (after, 4)):
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
        result = step(state, PlayCard(0))
        assert result.energy == expected
        assert len(result.orbs) == 3


def test_orb_threshold_is_a_numeric_encoder_input():
    three = CardDefinition("three", 0, (
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=3),))
    two = CardDefinition("two", 0, (
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=2),))
    three_tokens = mechanic_tokens(three)
    two_tokens = mechanic_tokens(two)
    assert next(token.min_orbs for token in three_tokens
                if token.effect_type == EffectType.GAIN_ENERGY) > next(
                    token.min_orbs for token in two_tokens
                    if token.effect_type == EffectType.GAIN_ENERGY)
    assert any(token.kind == 307 and token.resource == Resource.ORBS_IN_PLAY
               and token.amount > 0 for token in three_tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(three).shape == (16,)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=-1)
