"""An event can open the same shop actions while retaining its event room."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EventDefinition,
                           EventOptionDefinition, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, open_shop, purge_at_shop,
                           purchase_shop_card, start_event)
from spire_rl.game.content.board_game.cards import ANGER


EVENT = EventDefinition("shop event", (EventOptionDefinition(
    "browse", opens_shop=True),))


def test_event_shop_opens_stock_and_allows_purchase_and_paid_purge():
    state = new_run((ANGER.key,), {ANGER.key: ANGER}, player_hp=10, gold=20,
                    character=BoardGameClass.IRONCLAD,
                    relic_deck=("BGAnchor", "BGAkabeko", "BGBlood Vial"),
                    potion_deck=("BGBlock Potion", "BGWeak Potion",
                                 "BGEnergy Potion"))
    state = start_event(enter_room(state, RoomKind.EVENT), EVENT)
    assert available_event_options(state) == ("browse",)
    opened = choose_event_option(state, "browse")
    assert opened.current_room == RoomKind.EVENT
    assert opened.event_resolved and opened.shop_open and opened.shop_access
    assert len(opened.shop_cards) == 6
    assert len(opened.shop_relics) == len(opened.shop_potions) == 3
    assert purchase_shop_card(opened, 0).gold < opened.gold
    purged = purge_at_shop(opened, 0)
    assert purged.deck == () and purged.gold == 17
    assert any(token.kind == 230 and token.room_kind == RoomKind.SHOP
               for token in mechanic_tokens(EVENT))
    departed = enter_room(opened, RoomKind.COMBAT)
    assert not departed.shop_open and not departed.shop_access


def test_shop_option_rejects_invalid_combinations_and_no_character():
    with pytest.raises(ValueError, match="event option"):
        EventOptionDefinition("bad", opens_shop=True, next_stage="later")
    state = start_event(enter_room(new_run((), {}, player_hp=10), RoomKind.EVENT), EVENT)
    assert available_event_options(state) == ()
    with pytest.raises(ValueError, match="board-game character"):
        choose_event_option(state, "browse")
    with pytest.raises(ValueError, match="shop stock"):
        open_shop(state)
