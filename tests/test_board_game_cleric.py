"""The Cleric's printed board-game costs and three services."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.events import CLERIC, EVENTS


def _room(*, gold=3, hp=5):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    return enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key), cards,
                              player_hp=hp, player_max_hp=8, gold=gold),
                      RoomKind.EVENT)


def test_cleric_heals_three_up_to_max_hp_for_one_gold():
    result = choose_event_option(start_event(_room(gold=1, hp=7), CLERIC),
                                 "heal")
    assert (result.player_hp, result.player_max_hp, result.gold) == (8, 8, 0)


def test_cleric_upgrades_one_chosen_card_for_two_gold():
    room = _room(gold=2)
    result = choose_event_option(start_event(room, CLERIC), "upgrade",
                                 upgrade_card_indices=(1,))
    assert (result.gold, result.deck) == (
        0, (STRIKE_RED.key, DEFEND_RED.upgrade.key))
    assert room.gold == 2 and room.deck[1] == DEFEND_RED.key


def test_cleric_removes_one_chosen_card_for_three_gold():
    result = choose_event_option(start_event(_room(), CLERIC), "remove",
                                 remove_card_indices=(0,))
    assert (result.gold, result.deck) == (0, (DEFEND_RED.key,))


def test_cleric_does_not_charge_when_removal_picker_is_empty():
    fixed = CardDefinition("fixed", 0, (), purgeable=False)
    room = enter_room(new_run((fixed.key,), {fixed.key: fixed},
                              player_hp=10, gold=3), RoomKind.EVENT)
    started = start_event(room, CLERIC)
    assert "remove" in available_event_options(started)
    result = choose_event_option(started, "remove")
    assert (result.gold, result.deck) == (3, (fixed.key,))
    assert result.event_resolved


def test_cleric_disables_unaffordable_services_and_allows_leaving():
    started = start_event(_room(gold=0), CLERIC)
    assert available_event_options(started) == ("leave",)
    with pytest.raises(ValueError, match="requires more gold"):
        choose_event_option(started, "heal")
    assert choose_event_option(started, "leave").gold == 0


def test_cleric_is_registered_and_encodes_costs_with_hp_and_deck_effects():
    assert EVENTS[CLERIC.key] is CLERIC
    tokens = mechanic_tokens(CLERIC)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert sum(token.kind == 191 and token.resource == Resource.PLAYER_GOLD
               for token in tokens) == 3
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.kind == 316 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
