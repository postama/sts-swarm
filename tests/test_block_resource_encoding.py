"""Block gain effects expose the resource they change to the encoder."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      Resource, Target, Trigger)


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


def test_metallicize_links_future_block_to_player_block_with_magnitude():
    card = CardDefinition("metallicize-card", 0, (
        Effect(EffectType.GAIN_METALLICIZE, 2, Target.SELF),), power=True)
    assert any(token.effect_type == EffectType.GAIN_METALLICIZE
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(card))
    assert any(token.kind == 305
               and token.effect_type == EffectType.GAIN_BLOCK
               and token.trigger == Trigger.END_TURN
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(card))


def test_block_retention_effects_link_to_existing_player_block():
    for effect_type in (EffectType.GAIN_BARRICADE,
                        EffectType.GAIN_BLOCK_RETENTION):
        card = CardDefinition(f"retention-{effect_type.name}", 0, (
            Effect(effect_type, 0 if effect_type == EffectType.GAIN_BARRICADE else 1,
                   Target.SELF),
        ))
        assert any(token.kind == 5
                   and token.effect_type == effect_type
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in mechanic_tokens(card))


def test_enemy_block_removal_and_clear_share_enemy_block_resource():
    card = CardDefinition("remove-enemy-block", 0, (
        Effect(EffectType.REMOVE_BLOCK, 0, Target.ENEMY),
        Effect(EffectType.CLEAR_BLOCK, 0, Target.ENEMY),
    ))
    tokens = mechanic_tokens(card)
    for effect_type in (EffectType.REMOVE_BLOCK, EffectType.CLEAR_BLOCK):
        assert any(token.effect_type == effect_type
                   and token.resource == Resource.ENEMY_BLOCK
                   for token in tokens)
