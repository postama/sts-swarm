"""Block gain effects expose the resource they change to the encoder."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      Resource, Target)


def test_plain_and_conditional_block_gain_share_block_resource():
    plain = CardDefinition("plain-block", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),))
    conditional = CardDefinition("conditional-block", 0, (
        Effect(EffectType.GAIN_BLOCK_IF_NO_BLOCK, 1, Target.SELF),))
    for card, expected_type in ((plain, EffectType.GAIN_BLOCK),
                                (conditional, EffectType.GAIN_BLOCK_IF_NO_BLOCK)):
        assert any(token.effect_type == expected_type
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in mechanic_tokens(card))
