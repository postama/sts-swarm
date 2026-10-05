from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_GREEN


def test_strike_green():
    state = new_game(deck=(STRIKE_GREEN.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert STRIKE_GREEN.cost == 1
    assert result.enemy_hp == 29
    assert result.energy == 2


def test_upgraded_silent_strike_deals_two_damage():
    upgraded = STRIKE_GREEN.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)
