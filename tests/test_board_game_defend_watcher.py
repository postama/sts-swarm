from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_WATCHER


def test_defend_watcher():
    state = new_game(deck=(DEFEND_WATCHER.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_WATCHER.cost == 1
    assert result.block == 1
    assert result.energy == 2
