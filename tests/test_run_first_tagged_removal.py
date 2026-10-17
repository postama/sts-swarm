"""Automatic tagged deck removal prioritizes a base copy before upgrades."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardTag, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import DEFEND_RED, STRIKE_RED


REMOVE = Effect(EffectType.REMOVE_FIRST_TAGGED_CARD, 1, Target.SELF,
                required_card_tag=CardTag.STARTER_STRIKE)
EVENT = EventDefinition("first tagged", (
    EventOptionDefinition("remove", (REMOVE,)),
))


def _choose(deck):
    cards = {card.key: card for card in
             (STRIKE_RED, STRIKE_RED.upgrade, DEFEND_RED)}
    state = start_event(enter_room(new_run(deck, cards, player_hp=10),
                                   RoomKind.EVENT), EVENT)
    return choose_event_option(state, "remove")


def test_first_unupgraded_tagged_copy_takes_priority_over_earlier_upgrade():
    upgraded = STRIKE_RED.upgrade.key
    result = _choose((upgraded, DEFEND_RED.key, STRIKE_RED.key, upgraded))
    assert result.deck == (upgraded, DEFEND_RED.key, upgraded)


def test_falls_back_to_first_upgraded_copy_then_noops_without_tag():
    upgraded = STRIKE_RED.upgrade.key
    assert _choose((upgraded, DEFEND_RED.key, upgraded)).deck == (
        DEFEND_RED.key, upgraded)
    assert _choose((DEFEND_RED.key,)).deck == (DEFEND_RED.key,)


def test_first_tagged_removal_has_typed_deck_encoder_and_validation():
    assert any(token.effect_type == EffectType.REMOVE_FIRST_TAGGED_CARD
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_tag == CardTag.STARTER_STRIKE
               for token in mechanic_tokens(EVENT))
    with pytest.raises(ValueError, match="first tagged removal"):
        Effect(EffectType.REMOVE_FIRST_TAGGED_CARD, 1, Target.SELF)
    with pytest.raises(ValueError, match="first tagged removal"):
        Effect(EffectType.REMOVE_FIRST_TAGGED_CARD, 0, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE)
