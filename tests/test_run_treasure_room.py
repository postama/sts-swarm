"""Treasure rooms draw one relic from AbstractBGRelic's physical deck."""

import pytest

from spire_rl.game import (RoomKind, claim_relic_reward, enter_room, new_run)
from spire_rl.game.content.board_game.relics import ANCHOR, OLD_COIN


def test_treasure_draw_rotates_physical_deck_and_equips_relic_effect():
    run = new_run((), {}, player_hp=10, gold=1,
                  relic_deck=(OLD_COIN.key, ANCHOR.key),
                  relic_catalog={OLD_COIN.key: OLD_COIN, ANCHOR.key: ANCHOR})
    treasure = enter_room(run, RoomKind.TREASURE)
    assert treasure.pending_relic_rewards == (OLD_COIN.key,)
    assert treasure.relic_deck == (ANCHOR.key, OLD_COIN.key)
    assert treasure.gold == 1 and treasure.relics == ()
    with pytest.raises(ValueError, match="relic rewards"):
        enter_room(treasure, RoomKind.EVENT)
    claimed = claim_relic_reward(treasure, 0)
    assert claimed.relics == ()
    assert claimed.gold == 11
    assert claimed.relic_deck == (ANCHOR.key,)
    assert claimed.pending_relic_rewards == ()
    next_treasure = enter_room(claimed, RoomKind.TREASURE)
    assert next_treasure.pending_relic_rewards == (ANCHOR.key,)
    assert next_treasure.relic_deck == (ANCHOR.key,)


def test_treasure_requires_a_playable_relic_definition():
    run = new_run((), {}, player_hp=10, relic_deck=("missing",),
                  relic_catalog={})
    with pytest.raises(NotImplementedError, match="missing"):
        enter_room(run, RoomKind.TREASURE)
