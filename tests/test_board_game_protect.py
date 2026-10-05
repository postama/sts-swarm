from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PROTECT


def test_protect_is_retained_and_grants_three_block_when_played():
    state = new_game(deck=(PROTECT.key,), cards=CARDS, hand_size=1)
    after_turn = step(state, EndTurn())
    assert after_turn.hand == [PROTECT.key]
    result = step(after_turn, PlayCard(0))
    assert (result.block, result.energy) == (3, 1)
