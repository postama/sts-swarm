from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DISARM
from spire_rl.game.content.board_game.cards.disarm import UPGRADED


def test_disarm_applies_two_weak_and_exhausts():
    state = new_game(deck=(DISARM.key,), cards={DISARM.key: DISARM}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_weak, result.exhaust_pile, result.energy) == (2, [DISARM.key], 2)


def test_upgraded_disarm_applies_three_weak():
    assert DISARM.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_weak == 3
