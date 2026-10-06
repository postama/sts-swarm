from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DODGE_AND_ROLL
from spire_rl.game.content.board_game.cards.dodge_and_roll import UPGRADED


def test_dodge_and_roll_gains_two_separate_block():
    assert len(DODGE_AND_ROLL.effects) == 2
    state = new_game(deck=(DODGE_AND_ROLL.key,), cards={DODGE_AND_ROLL.key: DODGE_AND_ROLL},
                     hand_size=1)
    assert step(state, PlayCard(0)).block == 2


def test_upgraded_dodge_and_roll_gains_three():
    assert DODGE_AND_ROLL.upgraded() is UPGRADED
    assert len(UPGRADED.effects) == 3
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).block == 3
