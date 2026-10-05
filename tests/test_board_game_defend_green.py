from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_GREEN


def test_defend_green():
    state = new_game(deck=(DEFEND_GREEN.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_GREEN.cost == 1
    assert result.block == 1
    assert result.energy == 2
