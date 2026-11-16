"""Augmenter's HP costs, chosen upgrade, and two-card transform."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, BACKFLIP,
                                                      DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.events import AUGMENTER, EVENTS


def _room(deck=(STRIKE_RED.key, DEFEND_RED.key), *, hp=5):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    rewards = {card.key: card for card in (ANGER, BACKFLIP)}
    return enter_room(new_run(deck, cards, player_hp=hp,
                              normal_reward_deck=(ANGER.key, BACKFLIP.key),
                              reward_card_catalog=rewards), RoomKind.EVENT)


def test_augmenter_drink_vial_loses_one_hp_and_upgrades_chosen_card():
    room = _room()
    paid = choose_event_option(start_event(room, AUGMENTER), "drink_vial")
    assert paid.player_hp == 4 and paid.deck == room.deck
    assert available_event_options(paid) == ("choose_upgrade",)
    result = choose_event_option(paid, "choose_upgrade",
                                 upgrade_card_indices=(1,))
    assert (result.player_hp, result.deck) == (
        4, (STRIKE_RED.key, DEFEND_RED.upgrade.key))
    assert room.player_hp == 5 and room.deck[1] == DEFEND_RED.key


def test_augmenter_test_subject_loses_two_hp_and_transforms_two_cards():
    paid = choose_event_option(start_event(_room(), AUGMENTER), "test_subject")
    assert paid.player_hp == 3 and paid.deck == (STRIKE_RED.key, DEFEND_RED.key)
    assert available_event_options(paid) == ("choose_transform",)
    result = choose_event_option(paid, "choose_transform",
                                 transform_card_indices=(0, 1))
    assert (result.player_hp, result.deck) == (
        3, (ANGER.key, BACKFLIP.key))


def test_augmenter_requires_two_transformable_cards_and_allows_leave():
    started = start_event(_room(deck=(STRIKE_RED.key,)), AUGMENTER)
    assert available_event_options(started) == ("drink_vial", "leave")
    with pytest.raises(ValueError, match="requires more transformable cards"):
        choose_event_option(started, "test_subject")
    left = choose_event_option(started, "leave")
    assert left.player_hp == 5 and left.deck == (STRIKE_RED.key,)


def test_upgrade_choice_requires_an_upgradable_card():
    started = start_event(_room(deck=()), AUGMENTER)
    assert available_event_options(started) == ("leave",)
    with pytest.raises(ValueError, match="upgradable"):
        choose_event_option(started, "drink_vial", upgrade_card_indices=(0,))


def test_lethal_vial_cost_stops_before_card_upgrade():
    started = start_event(_room(hp=1), AUGMENTER)
    paid = choose_event_option(started, "drink_vial")
    assert paid.player_hp == 0 and paid.deck == started.deck
    assert available_event_options(paid) == ()
    with pytest.raises(ValueError, match="defeated run"):
        choose_event_option(paid, "choose_upgrade", upgrade_card_indices=(0,))


def test_augmenter_is_registered_and_encodes_hp_and_deck_tradeoffs():
    assert EVENTS[AUGMENTER.key] is AUGMENTER
    tokens = mechanic_tokens(AUGMENTER)
    assert sum(token.kind == 190 for token in tokens) == 5
    assert sum(token.kind == 212 for token in tokens) == 2
    assert any(token.kind == 192 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert sum(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP
               for token in tokens) == 2
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
