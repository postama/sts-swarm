from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FINESSE


def test_finesse_grants_block_draws_and_exhausts():
    state = new_game(deck=(FINESSE.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy, len(result.hand)) == (1, 3, 1)
    assert result.exhaust_pile == [FINESSE.key]


def test_upgraded_finesse_returns_to_discard_pile():
    upgraded = FINESSE.upgraded()
    state = new_game(deck=(upgraded.key,) * 2, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.block == 1
    assert result.hand == [upgraded.key]
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []
