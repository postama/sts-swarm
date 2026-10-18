"""Merchant Encounter uses the shop system and source first-event exception."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, RoomKind, available_event_options,
                           choose_event_option, enter_room, new_run,
                           purge_at_shop, purchase_shop_potion, start_event)
from spire_rl.game.content.board_game.cards import ANGER
from spire_rl.game.content.board_game.events import EVENTS, MERCHANT_ENCOUNTER
from spire_rl.game.content.board_game.relics import (DISCARDED_MERCHANT_EVENT,
                                                       SSSERPENT_HEAD)


def test_first_exordium_merchant_skips_shop_and_refunds_head_gold():
    state = new_run((), {}, player_hp=10, gold=2,
                    character=BoardGameClass.IRONCLAD, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    entered = enter_room(state, RoomKind.EVENT)
    assert entered.gold == 4
    skipped = start_event(entered, MERCHANT_ENCOUNTER)
    assert skipped.event_resolved and skipped.gold == 2
    assert DISCARDED_MERCHANT_EVENT in skipped.relics
    assert not skipped.shop_open and skipped.shop_cards == ()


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


def test_event_room_old_coin_price_remains_explicitly_unmapped():
    state = new_run((), {}, player_hp=10, floor_number=3,
                    character=BoardGameClass.IRONCLAD,
                    relic_deck=("BGOld Coin", "BGAnchor", "BGAkabeko"))
    state = start_event(enter_room(state, RoomKind.EVENT), MERCHANT_ENCOUNTER)
    with pytest.raises(NotImplementedError, match="shop relic has no playable price"):
        choose_event_option(state, "browse")
