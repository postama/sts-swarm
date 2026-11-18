"""Merchant card slots, prices, physical rotations, and purchases."""

import pytest

from spire_rl.game import (BoardGameClass, RoomKind, enter_room, new_run,
                           open_shop, purchase_shop_card)
from spire_rl.game.content.board_game.cards import (ANGER, APOTHEOSIS,
                                                     BATTLE_TRANCE, BLIND,
                                                     CARDS, EXHUME, SHRUG_IT_OFF, TRIP)
from spire_rl.game.content.board_game.relics import MOLTEN_EGG, TOXIC_EGG
from spire_rl.game import CardDefinition, CardRarity
from spire_rl.game.shop import shop_card_price
from spire_rl.game.colorless_reward_deck import COLORLESS_REWARD_CARDS
from spire_rl.game.normal_reward_deck import COMMON_CARDS, UNCOMMON_CARDS, golden_ticket_key
from spire_rl.game.rare_reward_deck import RARE_CARDS


def test_source_physical_card_pools_have_shop_prices():
    for pool in COMMON_CARDS.values():
        assert all(shop_card_price(CARDS[key]) == 2 for key in pool)
    for pool in UNCOMMON_CARDS.values():
        assert all(shop_card_price(CARDS[key]) == 3 for key in pool)
    for pool in RARE_CARDS.values():
        assert all(shop_card_price(CARDS[key]) == 6 for key in pool)
    assert {shop_card_price(CARDS[key]) for key in COLORLESS_REWARD_CARDS} == {3, 6}
    assert shop_card_price(CardDefinition("renamed", 0, (), rarity=CardRarity.COMMON)) == 2
    assert shop_card_price(CardDefinition("renamed", 0, (), rarity=CardRarity.RARE)) == 6


def test_shop_reveals_three_colored_and_three_colorless_and_buys_physical_copies():
    state = new_run((), {}, player_hp=10, gold=20,
                    character=BoardGameClass.IRONCLAD,
                    normal_reward_deck=(ANGER.key, BATTLE_TRANCE.key,
                                        "BGGoldenTicket_R", ANGER.key),
                    rare_reward_deck=(EXHUME.key,),
                    colorless_reward_deck=(APOTHEOSIS.key, BLIND.key,
                                           TRIP.key, BLIND.key))
    state = open_shop(enter_room(state, RoomKind.SHOP))
    assert tuple((offer.card_key, offer.price, offer.colorless)
                 for offer in state.shop_cards) == (
        (ANGER.key, 2, False), (BATTLE_TRANCE.key, 3, False),
        (EXHUME.key, 6, False), (APOTHEOSIS.key, 6, True),
        (BLIND.key, 3, True), (TRIP.key, 3, True))
    assert state.normal_reward_deck == (ANGER.key, ANGER.key,
                                        BATTLE_TRANCE.key, "BGGoldenTicket_R")
    assert state.colorless_reward_deck == (BLIND.key, APOTHEOSIS.key,
                                           BLIND.key, TRIP.key)
    with pytest.raises(ValueError, match="unopened shop"):
        open_shop(state)
    bought = purchase_shop_card(state, 0)
    assert bought.gold == 18 and bought.deck == (ANGER.key,)
    assert bought.normal_reward_deck == (ANGER.key, BATTLE_TRANCE.key,
                                         "BGGoldenTicket_R")
    bought = purchase_shop_card(bought, 1)
    assert bought.gold == 12 and bought.deck == (ANGER.key, EXHUME.key)
    assert bought.rare_reward_deck == ()
    bought = purchase_shop_card(bought, 1)
    assert bought.gold == 6 and bought.deck == (ANGER.key, EXHUME.key,
                                                APOTHEOSIS.key)
    assert APOTHEOSIS.key not in bought.colorless_reward_deck


def test_shop_purchases_consume_only_the_selected_offers_source_deck():
    character = BoardGameClass.IRONCLAD
    ticket = golden_ticket_key(character)
    run = new_run((), {}, player_hp=10, gold=20, character=character,
                  normal_reward_deck=(ticket, ANGER.key, BATTLE_TRANCE.key),
                  rare_reward_deck=(ANGER.key,),
                  colorless_reward_deck=(ANGER.key, BLIND.key, TRIP.key))
    opened = open_shop(enter_room(run, RoomKind.SHOP))

    bought = purchase_shop_card(opened, 0)
    assert bought.rare_reward_deck == ()
    assert bought.normal_reward_deck == opened.normal_reward_deck
    assert bought.colorless_reward_deck == opened.colorless_reward_deck

    bought = purchase_shop_card(bought, 0)
    assert bought.normal_reward_deck == (ticket, BATTLE_TRANCE.key)
    assert bought.colorless_reward_deck == opened.colorless_reward_deck

    bought = purchase_shop_card(bought, 1)
    assert bought.colorless_reward_deck == (BLIND.key, TRIP.key)
    assert bought.deck == (ANGER.key,) * 3


def test_shop_offers_each_physical_copy_at_most_once_when_decks_cycle():
    character = BoardGameClass.IRONCLAD
    ticket = golden_ticket_key(character)
    card = CardDefinition("shop-test-card", 0, (), rarity=CardRarity.COMMON)
    run = new_run((), {}, player_hp=10, gold=20, character=character,
                  normal_reward_deck=(ticket, ticket, card.key),
                  rare_reward_deck=(card.key,),
                  colorless_reward_deck=(card.key, card.key),
                  reward_card_catalog={card.key: card})

    opened = open_shop(enter_room(run, RoomKind.SHOP))
    assert [(offer.colorless, offer.from_rare) for offer in opened.shop_cards] == [
        (False, True), (False, False), (True, False), (True, False)]

    for _ in range(4):
        opened = purchase_shop_card(opened, 0)
    assert opened.shop_cards == ()
    assert opened.deck == (card.key,) * 4
    assert opened.normal_reward_deck == (ticket, ticket)
    assert opened.rare_reward_deck == opened.colorless_reward_deck == ()

    reopened = open_shop(enter_room(opened, RoomKind.SHOP))
    assert reopened.shop_open
    assert reopened.shop_cards == ()
    assert len(reopened.shop_relics) == len(reopened.shop_potions) == 3


def test_shop_can_stock_colorless_cards_with_an_empty_normal_deck():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                  normal_reward_deck=(), colorless_reward_deck=(BLIND.key,))
    opened = open_shop(enter_room(run, RoomKind.SHOP))
    assert tuple((offer.card_key, offer.colorless) for offer in opened.shop_cards) == (
        (BLIND.key, True),)


def test_shop_card_purchase_requires_gold_and_visible_stock():
    state = enter_room(new_run((), {}, player_hp=10, gold=0,
                               character=BoardGameClass.IRONCLAD), RoomKind.SHOP)
    with pytest.raises(ValueError, match="not open"):
        purchase_shop_card(state, 0)
    state = open_shop(state)
    with pytest.raises(ValueError, match="more gold"):
        purchase_shop_card(state, 0)
    with pytest.raises(IndexError, match="offer index"):
        purchase_shop_card(state, 6)


def test_egg_relics_upgrade_visible_shop_previews_without_changing_physical_copies():
    state = new_run((), {}, player_hp=10, gold=20,
                    character=BoardGameClass.IRONCLAD,
                    relics=(MOLTEN_EGG, TOXIC_EGG),
                    normal_reward_deck=(ANGER.key, SHRUG_IT_OFF.key),
                    colorless_reward_deck=(BLIND.key, TRIP.key, APOTHEOSIS.key))
    opened = open_shop(enter_room(state, RoomKind.SHOP))
    offers = opened.shop_cards
    assert offers[0].card_key == ANGER.key
    assert offers[0].preview_card_key == ANGER.upgrade.key
    assert offers[1].card_key == SHRUG_IT_OFF.key
    assert offers[1].preview_card_key == SHRUG_IT_OFF.upgrade.key
    assert opened.relic_charges == (3, 3)
    bought = purchase_shop_card(opened, 0)
    assert bought.deck == (ANGER.upgrade.key,)
    assert ANGER.key not in bought.normal_reward_deck
    assert bought.relic_charges == (2, 3)
    bought = purchase_shop_card(bought, 0)
    assert bought.deck == (ANGER.upgrade.key, SHRUG_IT_OFF.upgrade.key)
    assert SHRUG_IT_OFF.key not in bought.normal_reward_deck
    assert bought.relic_charges == (2, 2)
