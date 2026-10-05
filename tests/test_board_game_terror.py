from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TERROR


def test_terror_applies_vulnerable_and_exhausts():
    state = new_game(deck=(TERROR.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_vulnerable, result.energy) == (1, 2)
    assert result.exhaust_pile == [TERROR.key]


def test_upgraded_terror_returns_to_discard():
    upgraded = TERROR.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == 1
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []
