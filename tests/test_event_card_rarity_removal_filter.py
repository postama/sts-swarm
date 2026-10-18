"""Card removal choices can be limited to source rarity categories."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardRarity, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, APPARITION, FEED


REMOVE = Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF,
                allowed_card_rarities=(CardRarity.UNCOMMON, CardRarity.RARE))
EVENT = EventDefinition("filtered", (
    EventOptionDefinition("trade", (REMOVE,)),
    EventOptionDefinition("leave"),
))


def _start(*cards):
    return start_event(enter_room(new_run(
        tuple(card.key for card in cards),
        {card.key: card for card in cards}, player_hp=10),
        RoomKind.EVENT), EVENT)


def test_only_purgeable_allowed_rarities_can_be_removed():
    state = _start(ANGER, APPARITION, FEED)
    assert available_event_options(state) == ("trade", "leave")
    with pytest.raises(ValueError, match="choose the required number"):
        choose_event_option(state, "trade")
    with pytest.raises(ValueError, match="distinct purgeable"):
        choose_event_option(state, "trade", remove_card_indices=(0,))
    removed = choose_event_option(state, "trade", remove_card_indices=(2,))
    assert removed.deck == (ANGER.key, APPARITION.key)


def test_option_is_unavailable_without_an_allowed_card():
    state = _start(ANGER)
    assert available_event_options(state) == ("leave",)
    with pytest.raises(ValueError, match="allowed rarity"):
        choose_event_option(state, "trade")


def test_filter_encodes_each_allowed_rarity_without_using_card_names():
    tokens = mechanic_tokens(EVENT)
    assert {(token.resource, token.card_rarity) for token in tokens
            if token.kind == 209} == {
                (Resource.MASTER_DECK_CARDS, CardRarity.UNCOMMON),
                (Resource.MASTER_DECK_CARDS, CardRarity.RARE),
            }
    renamed = EventDefinition("renamed", EVENT.options)
    assert mechanic_tokens(renamed) == tokens
    with pytest.raises(ValueError, match="card rarity filter"):
        Effect(EffectType.HEAL, 1, Target.SELF,
               allowed_card_rarities=(CardRarity.RARE,))
    with pytest.raises(ValueError, match="card rarity filter"):
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF,
               allowed_card_rarities=(CardRarity.RARE, CardRarity.RARE))
