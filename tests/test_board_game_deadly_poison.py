from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DEADLY_POISON
from spire_rl.game.content.board_game.cards.deadly_poison import UPGRADED


def test_deadly_poison_adds_one_poison():
    state = new_game(deck=(DEADLY_POISON.key,), cards={DEADLY_POISON.key: DEADLY_POISON}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.energy) == (1, 2)


def test_upgraded_deadly_poison_costs_zero():
    assert DEADLY_POISON.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.energy) == (1, 3)
