"""Source BGShopScreen has one paid purge per shop visit."""

import pytest

from spire_rl.game import (RoomKind, enter_room, new_run, purge_at_shop,
                           shop_purge_cost)
from spire_rl.game.content.board_game.cards import ANGER, ASCENDERS_BANE


@pytest.mark.parametrize("ascension,cost", [(0, 3), (7, 3), (8, 4), (20, 4)])
def test_paid_shop_purge_uses_source_ascension_price_once(ascension, cost):
    state = new_run((ANGER.key, ANGER.key), {ANGER.key: ANGER},
                    player_hp=10, gold=10, ascension=ascension)
    state = enter_room(state, RoomKind.SHOP)
    assert shop_purge_cost(state) == cost
    purged = purge_at_shop(state, 0)
    assert purged.deck == (ANGER.key,)
    assert purged.gold == 10 - cost and purged.shop_purge_used
    with pytest.raises(ValueError, match="already used"):
        purge_at_shop(purged, 0)
    next_shop = enter_room(purged, RoomKind.SHOP)
    assert not next_shop.shop_purge_used
    assert purge_at_shop(next_shop, 0).deck == ()


def test_shop_purge_checks_room_gold_and_card_eligibility():
    state = new_run((ASCENDERS_BANE.key,),
                    {ASCENDERS_BANE.key: ASCENDERS_BANE}, player_hp=10, gold=4)
    with pytest.raises(ValueError, match="shop room"):
        purge_at_shop(state, 0)
    state = enter_room(state, RoomKind.SHOP)
    with pytest.raises(ValueError, match="cannot be removed"):
        purge_at_shop(state, 0)
    assert state.gold == 4 and not state.shop_purge_used
    poor = enter_room(new_run((ANGER.key,), {ANGER.key: ANGER},
                              player_hp=10, gold=2), RoomKind.SHOP)
    with pytest.raises(ValueError, match="more gold"):
        purge_at_shop(poor, 0)
