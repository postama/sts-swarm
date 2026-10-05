from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IMPERVIOUS


def test_impervious_grants_six_block_then_exhausts():
    state = new_game(deck=(IMPERVIOUS.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (6, 1)
    assert result.exhaust_pile == [IMPERVIOUS.key]
    assert result.discard_pile == []
