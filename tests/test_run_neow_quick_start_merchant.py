"""Source quick-start handoff to a stocked ShopRoom."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Resource, RoomKind, RunRegion,
                           advance_region, enter_neow_quick_start_merchant,
                           enter_room, new_run, purchase_shop_potion)
from spire_rl.game.neow import NEOW_QUICK_START_MERCHANT


def _ready():
    state = new_run((), {}, player_hp=10, gold=40,
                    character=BoardGameClass.SILENT)
    return replace(state, neow_blessing_offered=True,
                   neow_quick_start_target=RunRegion.CITY,
                   neow_quick_start_upgrades_resolved=True)


def test_merchant_uses_existing_shop_inventory_and_purchases():
    state = _ready()
    with pytest.raises(ValueError, match="through its merchant"):
        enter_room(state, RoomKind.SHOP)
    with pytest.raises(ValueError, match="through its merchant"):
        advance_region(state, RunRegion.CITY)
    merchant = enter_neow_quick_start_merchant(state)
    assert merchant.current_room == RoomKind.SHOP
    assert merchant.shop_open and merchant.neow_quick_start_merchant_entered
    assert len(merchant.shop_cards) == 6
    assert len(merchant.shop_relics) == len(merchant.shop_potions) == 3
    assert merchant.gold == state.gold
    bought = purchase_shop_potion(merchant, 0)
    assert bought.gold < merchant.gold
    assert len(bought.potions) == 1
    with pytest.raises(ValueError, match="completed quick-start upgrades"):
        enter_neow_quick_start_merchant(merchant)
    with pytest.raises(ValueError, match="through its merchant"):
        enter_room(merchant, RoomKind.COMBAT)


def test_merchant_waits_for_rewards_and_encodes_room_type():
    state = _ready()
    with pytest.raises(ValueError, match="completed quick-start upgrades"):
        enter_neow_quick_start_merchant(replace(
            state, neow_quick_start_upgrades_resolved=False))
    with pytest.raises(ValueError, match="resolve quick-start rewards"):
        enter_neow_quick_start_merchant(replace(
            state, pending_normal_card_packs=1))
    tokens = mechanic_tokens(NEOW_QUICK_START_MERCHANT)
    assert any(token.kind == 247 and token.room_kind == RoomKind.SHOP
               and token.resource == Resource.RUN_ROOM for token in tokens)
    assert SemanticEntityEncoder()(NEOW_QUICK_START_MERCHANT).shape == (64,)
