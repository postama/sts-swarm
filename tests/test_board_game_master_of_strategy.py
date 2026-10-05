from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, MASTER_OF_STRATEGY


def test_master_of_strategy_draws_three_then_exhausts():
    state = new_game(deck=(MASTER_OF_STRATEGY.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 3
    assert result.energy == 3
    assert result.exhaust_pile == [MASTER_OF_STRATEGY.key]


def test_upgraded_master_of_strategy_draws_four_then_exhausts():
    upgraded = MASTER_OF_STRATEGY.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 4
    assert result.exhaust_pile == [upgraded.key]
