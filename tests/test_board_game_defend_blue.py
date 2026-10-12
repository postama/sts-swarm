from spire_rl.game import CardTag, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_BLUE


def test_defend_blue():
    state = new_game(deck=(DEFEND_BLUE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_BLUE.cost == 1
    assert DEFEND_BLUE.tags == (CardTag.STARTER_DEFEND,)
    assert result.block == 1
    assert result.energy == 2


def test_upgraded_blue_defend_grants_two_block():
    upgraded = DEFEND_BLUE.upgraded()
    assert upgraded.tags == (CardTag.STARTER_DEFEND,)
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)
