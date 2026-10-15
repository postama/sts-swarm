"""The Courier's spent Old Coin is an inert, nonpayable relic marker."""

import pytest

from spire_rl.game import EnemyDefinition, begin_combat, equip_relic, new_run, pay_relic
from spire_rl.game.content.board_game.relics import DISCARDED_OLD_COIN, RELICS
from spire_rl.game.relic_deck import BOARD_GAME_RELIC_DECK


def test_discarded_old_coin_is_inert_and_cannot_be_paid():
    state = new_run((), {}, player_hp=10, gold=3)
    equipped = equip_relic(state, DISCARDED_OLD_COIN)
    assert equipped.gold == 3
    assert equipped.relics == (DISCARDED_OLD_COIN,)
    assert begin_combat(equipped, EnemyDefinition("dummy", 5, 0)).relics == (DISCARDED_OLD_COIN,)
    with pytest.raises(ValueError, match="cannot be used as payment"):
        pay_relic(equipped, 0)
    assert RELICS[DISCARDED_OLD_COIN.key] is DISCARDED_OLD_COIN
    assert DISCARDED_OLD_COIN.key not in BOARD_GAME_RELIC_DECK
