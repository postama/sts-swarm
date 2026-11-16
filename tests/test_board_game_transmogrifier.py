"""Transmogrifier's one-card and two-card source choices."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, BACKFLIP,
                                                      DEFEND_RED, INJURY,
                                                      STRIKE_RED)
from spire_rl.game.content.board_game.events import EVENTS, TRANSMOGRIFIER
from spire_rl.game.content.board_game.relics import OMAMORI


def _room(*, relics=()):
    originals = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    rewards = {card.key: card for card in (ANGER, BACKFLIP)}
    return enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key), originals,
                              player_hp=10, relics=relics,
                              normal_reward_deck=(ANGER.key, BACKFLIP.key),
                              reward_card_catalog=rewards,
                              curse_deck=(INJURY.key,)), RoomKind.EVENT)


def test_transmogrifier_one_card_choice_draws_one_reward():
    room = _room()
    selected = choose_event_option(start_event(room, TRANSMOGRIFIER),
                                   "transform_one")
    assert selected.deck == room.deck
    assert available_event_options(selected) == ("choose_one",)
    result = choose_event_option(selected, "choose_one",
                                 transform_card_indices=(1,))
    assert result.deck == (STRIKE_RED.key, ANGER.key)
    assert result.curse_deck == (INJURY.key,)
    assert room.deck == (STRIKE_RED.key, DEFEND_RED.key)


def test_transmogrifier_double_choice_draws_two_rewards_and_curse():
    selected = choose_event_option(start_event(_room(), TRANSMOGRIFIER),
                                   "transform_two_and_curse")
    assert selected.deck == (STRIKE_RED.key, DEFEND_RED.key, INJURY.key)
    assert selected.curse_deck == ()
    assert available_event_options(selected) == ("choose_two",)
    result = choose_event_option(selected, "choose_two",
                                 transform_card_indices=(0, 1))
    assert result.deck == (INJURY.key, ANGER.key, BACKFLIP.key)
    assert result.curse_deck == ()
    assert result.event_resolved


def test_transmogrifier_curse_can_be_prevented_by_omamori():
    selected = choose_event_option(start_event(_room(relics=(OMAMORI,)),
                                               TRANSMOGRIFIER),
                                   "transform_two_and_curse")
    assert selected.deck == (STRIKE_RED.key, DEFEND_RED.key)
    result = choose_event_option(selected, "choose_two",
                                 transform_card_indices=(0, 1))
    assert result.deck == (ANGER.key, BACKFLIP.key)
    assert result.curse_deck == ()


def test_transmogrifier_is_registered_and_encodes_both_choices():
    assert EVENTS[TRANSMOGRIFIER.key] is TRANSMOGRIFIER
    tokens = mechanic_tokens(TRANSMOGRIFIER)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert sum(token.kind == 212 for token in tokens) == 2
    assert sum(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens) == 2
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
