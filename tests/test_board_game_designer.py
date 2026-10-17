"""Designer resolves its source costs and ordered deck choices."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EventOptionDefinition, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.events import DESIGNER, EVENTS


def _started(*, gold=5):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED)}
    return start_event(enter_room(
        new_run((STRIKE_RED.key, DEFEND_RED.key), cards,
                player_hp=10, gold=gold), RoomKind.EVENT), DESIGNER)


def test_designer_adjustments_upgrades_one_card_for_two_gold():
    result = choose_event_option(_started(), "adjustments",
                                 upgrade_card_indices=(1,))
    assert result.deck == (STRIKE_RED.key, DEFEND_RED.upgrade.key)
    assert (result.gold, result.player_hp) == (3, 10)


def test_designer_cleanup_removes_one_card_for_three_gold():
    result = choose_event_option(_started(), "cleanup",
                                 remove_card_indices=(0,))
    assert result.deck == (DEFEND_RED.key,)
    assert result.gold == 2


def test_designer_full_service_removes_then_upgrades_remaining_card():
    result = choose_event_option(_started(), "full_service",
                                 remove_card_indices=(0,),
                                 upgrade_card_indices=(0,))
    assert result.deck == (DEFEND_RED.upgrade.key,)
    assert result.gold == 0


def test_designer_punch_and_affordability():
    poor = _started(gold=0)
    assert available_event_options(poor) == ("punched",)
    result = choose_event_option(poor, "punched")
    assert (result.player_hp, result.gold) == (9, 0)


def test_designer_cleanup_is_disabled_for_empty_deck():
    empty = start_event(enter_room(new_run((), {}, player_hp=10, gold=5),
                                   RoomKind.EVENT), DESIGNER)
    assert available_event_options(empty) == ("punched",)
    with pytest.raises(ValueError, match="master-deck cards"):
        choose_event_option(empty, "cleanup")
    with pytest.raises(ValueError, match="valid effects"):
        EventOptionDefinition("invalid", min_master_deck_cards=-1)


def test_designer_registry_and_encoder_preserve_costs_and_effect_order():
    assert EVENTS[DESIGNER.key] is DESIGNER
    tokens = mechanic_tokens(DESIGNER)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert sum(token.kind == 191 and token.resource == Resource.PLAYER_GOLD
               for token in tokens) == 3
    assert any(token.kind == 195 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    effects = [token.effect_type for token in tokens if token.kind == 5]
    assert effects == [EffectType.LOSE_GOLD,
                       EffectType.UPGRADE_MASTER_DECK_CARDS,
                       EffectType.LOSE_GOLD,
                       EffectType.REMOVE_MASTER_DECK_CARDS,
                       EffectType.LOSE_GOLD,
                       EffectType.REMOVE_MASTER_DECK_CARDS,
                       EffectType.UPGRADE_MASTER_DECK_CARDS,
                       EffectType.LOSE_HP]
