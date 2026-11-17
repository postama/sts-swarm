"""Merchant Encounter uses the shop system and source first-event exception."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, RoomKind, available_event_options,
                           choose_event_option, enter_room, new_run,
                           purge_at_shop, purchase_shop_potion,
                           purchase_shop_relic, start_event)
from spire_rl.game.content.board_game.cards import ANGER
from spire_rl.game.content.board_game.events import (BIG_FISH, EVENTS,
                                                      HALLWAY_ENCOUNTER,
                                                      MERCHANT_ENCOUNTER)
from spire_rl.game.content.board_game.relics import (DISCARDED_MERCHANT_EVENT,
                                                       SSSERPENT_HEAD,
                                                       ANCHOR)


def test_first_exordium_merchant_skips_shop_and_refunds_head_gold():
    state = new_run((), {}, player_hp=10, gold=2,
                    character=BoardGameClass.IRONCLAD, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    entered = enter_room(state, RoomKind.EVENT)
    assert entered.gold == 4
    skipped = start_event(entered, MERCHANT_ENCOUNTER)
    assert skipped.event_replacement_pending and not skipped.event_resolved
    assert skipped.current_room == RoomKind.EVENT and skipped.gold == 2
    assert DISCARDED_MERCHANT_EVENT in skipped.relics
    assert not skipped.shop_open and skipped.shop_cards == ()
    with pytest.raises(ValueError, match="replacement Event"):
        enter_room(skipped, RoomKind.COMBAT)
    with pytest.raises(ValueError, match="cannot repeat"):
        start_event(skipped, MERCHANT_ENCOUNTER)
    replacement = start_event(skipped, BIG_FISH)
    assert replacement.active_event == BIG_FISH
    assert not replacement.event_replacement_pending
    assert replacement.floor_number == 2
    resolved = choose_event_option(replacement, "banana")
    assert resolved.event_resolved and resolved.player_hp == 10
    assert resolved.gold == 2 and resolved.relics == skipped.relics


def test_later_merchant_opens_stock_purchases_and_purge():
    state = new_run((ANGER.key,), {ANGER.key: ANGER}, player_hp=10, gold=20,
                    character=BoardGameClass.IRONCLAD, floor_number=3,
                    relic_deck=("BGAnchor", "BGAkabeko", "BGBlood Vial"),
                    potion_deck=("BGBlock Potion", "BGWeak Potion",
                                 "BGEnergy Potion"))
    state = start_event(enter_room(state, RoomKind.EVENT), MERCHANT_ENCOUNTER)
    assert available_event_options(state) == ("browse",)
    shop = choose_event_option(state, "browse")
    assert shop.event_resolved and shop.shop_open and shop.shop_access
    assert len(shop.shop_cards) == 6
    assert len(shop.shop_relics) == len(shop.shop_potions) == 3
    assert purchase_shop_potion(shop, 0).gold < shop.gold
    purged = purge_at_shop(shop, 0)
    assert purged.deck == () and purged.gold == 17
    assert EVENTS[MERCHANT_ENCOUNTER.key] is MERCHANT_ENCOUNTER
    assert {230, 226} <= {token.kind for token in mechanic_tokens(MERCHANT_ENCOUNTER)}


def test_multiple_first_floor_skips_keep_the_same_event_room_and_gold():
    state = new_run((), {}, player_hp=10, gold=1, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    first = start_event(enter_room(state, RoomKind.EVENT), MERCHANT_ENCOUNTER)
    second = start_event(first, HALLWAY_ENCOUNTER)
    assert second.event_replacement_pending
    assert second.event_replacement_skipped_keys == frozenset({
        MERCHANT_ENCOUNTER.key, HALLWAY_ENCOUNTER.key})
    assert second.gold == 1 and second.floor_number == 2
    with pytest.raises(ValueError, match="cannot repeat"):
        start_event(second, MERCHANT_ENCOUNTER)
    replacement = start_event(second, BIG_FISH)
    assert replacement.active_event == BIG_FISH
    assert replacement.event_replacement_skipped_keys == frozenset()


def test_merchant_event_discards_old_coin_and_redraws_before_pricing():
    state = new_run((), {}, player_hp=10, gold=10, floor_number=3,
                    character=BoardGameClass.IRONCLAD,
                    relic_deck=("BGOld Coin", "BGAnchor", "BGAkabeko",
                                "BGBlood Vial"))
    state = start_event(enter_room(state, RoomKind.EVENT), MERCHANT_ENCOUNTER)
    shop = choose_event_option(state, "browse")
    assert shop.current_room == RoomKind.EVENT
    assert tuple(offer.relic_key for offer in shop.shop_relics) == (
        "BGAnchor", "BGAkabeko", "BGBlood Vial")
    assert "BGOld Coin" not in shop.relic_deck
    assert shop.gold == 10
    assert shop.relics == ()
    purchased = purchase_shop_relic(shop, 0)
    assert purchased.relics == (ANCHOR,)
    assert purchased.gold == 10 - shop.shop_relics[0].price
