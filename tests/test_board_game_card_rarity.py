"""Playable card rarity comes from source constructors and reaches the encoder."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, CardRarity
from spire_rl.game.card_rarity_catalog import RARITY_NAME_BY_KEY
from spire_rl.game.content.board_game.cards import (ANGER, APPARITION, CARDS,
                                                     FEED, INJURY, STRIKE_RED)
from spire_rl.game.normal_reward_deck import COMMON_CARDS, UNCOMMON_CARDS
from spire_rl.game.rare_reward_deck import RARE_CARDS


@pytest.mark.parametrize("card,rarity", (
    (STRIKE_RED, CardRarity.BASIC),
    (ANGER, CardRarity.COMMON),
    (APPARITION, CardRarity.UNCOMMON),
    (FEED, CardRarity.RARE),
    (INJURY, CardRarity.CURSE),
))
def test_source_rarity_is_structured_and_encodable(card, rarity):
    assert card.rarity == rarity
    assert any(token.kind == 2 and token.card_rarity == rarity
               for token in mechanic_tokens(card))
    renamed = replace(card, key="unseen name")
    assert mechanic_tokens(renamed) == mechanic_tokens(card)
    assert SemanticEntityEncoder()(card).shape == (64,)


def test_source_rarity_covers_every_playable_base_and_upgrade():
    base_keys = {key.removesuffix("+") for key in CARDS}
    assert base_keys == RARITY_NAME_BY_KEY.keys()
    assert all(card.rarity is not None for card in CARDS.values())
    assert len(base_keys) == 301


def test_reward_deck_rarity_categories_match_source_metadata():
    for decks, rarity in ((COMMON_CARDS, CardRarity.COMMON),
                          (UNCOMMON_CARDS, CardRarity.UNCOMMON),
                          (RARE_CARDS, CardRarity.RARE)):
        for deck in decks.values():
            assert all(CARDS[key].rarity == rarity for key in deck)


def test_custom_card_can_specify_rarity_and_invalid_value_is_rejected():
    card = CardDefinition("custom", 0, (), rarity=CardRarity.SPECIAL)
    assert card.rarity == CardRarity.SPECIAL
    with pytest.raises(ValueError, match="card rarity"):
        CardDefinition("custom", 0, (), rarity=2)
