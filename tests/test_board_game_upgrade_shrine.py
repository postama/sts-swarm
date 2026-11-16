"""Upgrade Shrine's chosen and random card upgrade outcomes."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import BASH, DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.events import EVENTS, UPGRADE_SHRINE


def _room(deck=None, *, seed=0):
    originals = (STRIKE_RED, DEFEND_RED, BASH)
    cards = {card.key: card for card in originals}
    cards.update({card.upgrade.key: card.upgrade for card in originals})
    if deck is None:
        deck = tuple(card.key for card in originals)
    return enter_room(new_run(deck, cards, player_hp=6, event_seed=seed),
                      RoomKind.EVENT)


def test_upgrade_shrine_pray_upgrades_chosen_card_only():
    room = _room()
    result = choose_event_option(start_event(room, UPGRADE_SHRINE), "pray",
                                 upgrade_card_indices=(1,))
    assert (result.player_hp, result.deck) == (
        6, (STRIKE_RED.key, DEFEND_RED.upgrade.key, BASH.key))
    assert room.deck[1] == DEFEND_RED.key


def test_upgrade_shrine_sacrifice_loses_hp_then_randomly_upgrades_two():
    room = _room(seed=11)
    result = choose_event_option(start_event(room, UPGRADE_SHRINE), "sacrifice")
    assert result.player_hp == 4
    assert sum(key.endswith("+") for key in result.deck) == 2
    assert result.deck == choose_event_option(
        start_event(_room(seed=11), UPGRADE_SHRINE), "sacrifice").deck
    assert result.event_rng_state != room.event_rng_state
    assert room.player_hp == 6


def test_upgrade_shrine_pray_disabled_without_upgradable_cards():
    started = start_event(_room(deck=()), UPGRADE_SHRINE)
    assert available_event_options(started) == ("sacrifice",)
    result = choose_event_option(started, "sacrifice")
    assert result.player_hp == 4 and result.deck == ()


def test_upgrade_shrine_sacrifice_upgrades_only_available_card():
    started = start_event(_room(deck=(STRIKE_RED.key, BASH.upgrade.key)),
                          UPGRADE_SHRINE)
    result = choose_event_option(started, "sacrifice")
    assert result.player_hp == 4
    assert result.deck == (STRIKE_RED.upgrade.key, BASH.upgrade.key)


def test_upgrade_shrine_is_registered_with_distinct_random_effect():
    assert EVENTS[UPGRADE_SHRINE.key] is UPGRADE_SHRINE
    tokens = mechanic_tokens(UPGRADE_SHRINE)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert any(token.kind == 193 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
