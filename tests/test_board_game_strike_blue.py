from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_BLUE


def test_strike_blue():
    state = new_game(deck=(STRIKE_BLUE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert STRIKE_BLUE.cost == 1
    assert result.enemy_hp == 29
    assert result.energy == 2


def test_upgraded_strike_blue_is_free():
    upgraded = STRIKE_BLUE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)
