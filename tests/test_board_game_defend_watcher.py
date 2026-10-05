from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_WATCHER


def test_defend_watcher():
    state = new_game(deck=(DEFEND_WATCHER.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_WATCHER.cost == 1
    assert result.block == 1
    assert result.energy == 2


def test_upgraded_watcher_defend_grants_two_block():
    upgraded = DEFEND_WATCHER.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)
