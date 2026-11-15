"""A removal service only charges when a card can actually be purged."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)


SERVICE = EventDefinition("conditional-removal-service", (
    EventOptionDefinition("remove", (
        Effect(EffectType.LOSE_GOLD, 3, Target.SELF,
               requires_purgeable_master_deck_card=True),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=3),
))


def test_conditional_payment_depends_on_remaining_purgeable_copy():
    fixed = CardDefinition("fixed", 0, (), purgeable=False)
    loose = CardDefinition("loose", 0, ())
    cards = {card.key: card for card in (fixed, loose)}
    room = enter_room(new_run((fixed.key,), cards, player_hp=10, gold=3),
                      RoomKind.EVENT)
    empty_picker = choose_event_option(start_event(room, SERVICE), "remove")
    assert (empty_picker.gold, empty_picker.deck) == (3, (fixed.key,))

    room_with_choice = enter_room(new_run(
        (fixed.key, loose.key), cards, player_hp=10, gold=3),
        RoomKind.EVENT)
    paid = choose_event_option(start_event(room_with_choice, SERVICE),
                               "remove", remove_card_indices=(1,))
    assert (paid.gold, paid.deck) == (0, (fixed.key,))


def test_conditional_payment_has_typed_model_input_and_valid_effect_scope():
    tokens = mechanic_tokens(SERVICE)
    assert any(token.kind == 316
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(SERVICE).shape == (16,)
    with pytest.raises(ValueError, match="purgeable-card payment"):
        Effect(EffectType.HEAL, 3, Target.SELF,
               requires_purgeable_master_deck_card=True)
