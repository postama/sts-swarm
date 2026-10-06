from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import ENTRENCH
from spire_rl.game.content.board_game.cards.entrench import UPGRADED


def test_entrench_doubles_block_and_exhausts():
    state = new_game(deck=(ENTRENCH.key,), cards={ENTRENCH.key: ENTRENCH}, hand_size=1)
    state.block = 3
    result = step(state, PlayCard(0))
    assert (result.block, result.exhaust_pile) == (6, [ENTRENCH.key])


def test_upgraded_entrench_returns_to_discard():
    assert ENTRENCH.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.block = 2
    result = step(state, PlayCard(0))
    assert (result.block, result.discard_pile) == (4, [UPGRADED.key])
