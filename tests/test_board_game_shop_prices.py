"""Courier item prices cover every drawable, purchasable item."""

from spire_rl.game.potion_deck import BOARD_GAME_POTION_DECK, POTION_DRAW_ID
from spire_rl.game.relic_deck import BOARD_GAME_RELIC_DECK
from spire_rl.game.shop_prices import POTION_PRICES, RELIC_PRICES


def test_source_prices_cover_every_courier_draw_except_old_coin():
    assert set(BOARD_GAME_RELIC_DECK) - set(RELIC_PRICES) == {"BGOld Coin"}
    assert {POTION_DRAW_ID.get(key, key) for key in BOARD_GAME_POTION_DECK} == set(POTION_PRICES)
    assert RELIC_PRICES["BGGolden Idol"] == 4
    assert RELIC_PRICES["BGIncense Burner"] == 11
    assert POTION_PRICES["BGGhostInAJar"] == 4
    assert all(price > 0 for price in (*RELIC_PRICES.values(), *POTION_PRICES.values()))
