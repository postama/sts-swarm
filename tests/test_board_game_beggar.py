"""Beggar's source pay, purge, and leave choices."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           CardDefinition,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import DEFEND_RED, INJURY, STRIKE_RED
from spire_rl.game.content.board_game.events import BEGGAR, EVENTS


def test_beggar_pays_two_gold_and_removes_chosen_master_deck_card():
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    room = enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key), cards,
                              player_hp=10, gold=2), RoomKind.EVENT)
    started = start_event(room, BEGGAR)
    assert available_event_options(started) == ("pay_and_purge", "leave")
    paid = choose_event_option(started, "pay_and_purge",
                               remove_card_indices=(0,))
    assert (paid.gold, paid.deck) == (0, (DEFEND_RED.key,))
    assert paid.event_resolved and paid.active_event is None
    assert room.gold == 2 and room.deck == (STRIKE_RED.key, DEFEND_RED.key)


def test_beggar_disables_payment_without_two_gold_but_allows_leaving():
    room = enter_room(new_run((), {}, player_hp=10, gold=1), RoomKind.EVENT)
    started = start_event(room, BEGGAR)
    assert available_event_options(started) == ("leave",)
    with pytest.raises(ValueError, match="requires more gold"):
        choose_event_option(started, "pay_and_purge")
    left = choose_event_option(started, "leave")
    assert left.gold == 1 and left.event_resolved


def test_beggar_picker_accepts_curses_but_rejects_unpurgeable_cards():
    fixed = CardDefinition("fixed", 0, (), purgeable=False)
    cards = {card.key: card for card in (STRIKE_RED, INJURY, fixed)}
    started = start_event(enter_room(new_run(
        (STRIKE_RED.key, fixed.key, INJURY.key), cards,
        player_hp=10, gold=2), RoomKind.EVENT), BEGGAR)
    with pytest.raises(ValueError, match="purgeable"):
        choose_event_option(started, "pay_and_purge",
                            remove_card_indices=(1,))
    purged = choose_event_option(started, "pay_and_purge",
                                 remove_card_indices=(2,))
    assert purged.deck == (STRIKE_RED.key, fixed.key)
    assert purged.gold == 0
    assert started.deck[-1] == INJURY.key and started.gold == 2


def test_beggar_encoder_exposes_gold_cost_and_deck_removal():
    assert EVENTS[BEGGAR.key] is BEGGAR
    tokens = mechanic_tokens(BEGGAR)
    assert any(token.kind == 191 and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
