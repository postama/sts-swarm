"""Physical relic/potion slots, source prices, and purchases."""

import pytest

from spire_rl.game import (BoardGameClass, RoomKind, enter_room, new_run,
                           open_shop, purchase_shop_potion,
                           purchase_shop_relic)
from spire_rl.game.content.board_game.relics import ANCHOR
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def _shop(*, gold=25, potions=()):
    state = new_run((), {}, player_hp=10, gold=gold,
                    character=BoardGameClass.IRONCLAD, potions=potions,
                    relic_deck=("BGOld Coin", "BGAnchor", "BGAkabeko",
                                "BGBlood Vial"),
                    potion_deck=("BGBlock Potion", "BGWeak Potion",
                                 "BGEnergy Potion"))
    return open_shop(enter_room(state, RoomKind.SHOP))


def test_shop_skips_old_coin_and_discounts_first_relic():
    state = _shop()
    assert tuple((offer.relic_key, offer.price) for offer in state.shop_relics) == (
        (ANCHOR.key, 5), ("BGAkabeko", 6), ("BGBlood Vial", 6))
    assert tuple((offer.potion_key, offer.price) for offer in state.shop_potions) == (
        ("BGBlock Potion", 2), ("BGWeak_Potion", 2), ("BGEnergy Potion", 2))
    assert state.relics == ()
    assert state.relic_deck == ("BGAnchor", "BGAkabeko", "BGBlood Vial")
    relic_bought = purchase_shop_relic(state, 0)
    assert relic_bought.gold == 20 and ANCHOR in relic_bought.relics
    assert relic_bought.relic_deck == ("BGAkabeko", "BGBlood Vial")
    assert len(relic_bought.shop_relics) == 2
    potion_bought = purchase_shop_potion(relic_bought, 0)
    assert potion_bought.gold == 18 and potion_bought.potions == (BLOCK_POTION,)
    assert len(potion_bought.shop_potions) == 2


@pytest.mark.parametrize("copies", [1, 2])
def test_shop_reopens_after_buying_the_only_available_relic(copies):
    run = new_run((), {}, player_hp=10, gold=25,
                  character=BoardGameClass.IRONCLAD,
                  relic_deck=("BGOld Coin",) + (ANCHOR.key,) * copies)
    shop = open_shop(enter_room(run, RoomKind.SHOP))
    assert tuple((offer.relic_key, offer.price) for offer in shop.shop_relics) == (
        (ANCHOR.key, 5),)
    assert shop.relic_deck == (ANCHOR.key,) * copies

    bought = purchase_shop_relic(shop, 0)
    reopened = open_shop(enter_room(bought, RoomKind.SHOP))
    assert reopened.shop_relics == ()
    assert reopened.relic_deck == (ANCHOR.key,) * (copies - 1)
    assert reopened.shop_cards and reopened.shop_potions


def test_shop_item_purchase_checks_gold_inventory_and_index():
    poor = _shop(gold=0)
    with pytest.raises(ValueError, match="more gold"):
        purchase_shop_relic(poor, 0)
    with pytest.raises(IndexError, match="offer index"):
        purchase_shop_potion(poor, 3)
    full = _shop(potions=(BLOCK_POTION,) * 3)
    with pytest.raises(ValueError, match="open inventory slot"):
        purchase_shop_potion(full, 0)
