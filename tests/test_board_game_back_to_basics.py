"""Back to Basics source choices resolve through shared deck effects."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardTag, EffectType, Resource, RoomKind,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.events import BACK_TO_BASICS, EVENTS


def _room():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    return enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key,
                               STRIKE_RED.key, DEFEND_RED.key), cards,
                              player_hp=10), RoomKind.EVENT)


def test_back_to_basics_removes_one_chosen_purgeable_card():
    room = _room()
    result = choose_event_option(start_event(room, BACK_TO_BASICS), "remove",
                                 remove_card_indices=(2,))
    assert result.deck == (STRIKE_RED.key, DEFEND_RED.key, DEFEND_RED.key)
    assert room.deck[2] == STRIKE_RED.key


def test_back_to_basics_upgrades_first_starter_strike_and_defend():
    result = choose_event_option(start_event(_room(), BACK_TO_BASICS),
                                 "upgrade_starters")
    assert result.deck == (STRIKE_RED.upgrade.key, DEFEND_RED.upgrade.key,
                           STRIKE_RED.key, DEFEND_RED.key)
    assert result.event_resolved


def test_back_to_basics_is_registered_with_two_tagged_upgrade_effects():
    assert EVENTS[BACK_TO_BASICS.key] is BACK_TO_BASICS
    tokens = mechanic_tokens(BACK_TO_BASICS)
    assert sum(token.kind == 190 for token in tokens) == 2
    upgrades = [token for token in tokens
                if token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD]
    assert [token.card_tag for token in upgrades] == [
        CardTag.STARTER_STRIKE, CardTag.STARTER_DEFEND]
    assert all(token.resource == Resource.MASTER_DECK_CARDS
               for token in upgrades)
