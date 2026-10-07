import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step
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
    assert mechanic_tokens(three)[-1].min_orbs > mechanic_tokens(two)[-1].min_orbs
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(three).shape == (16,)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF, min_orbs=-1)
