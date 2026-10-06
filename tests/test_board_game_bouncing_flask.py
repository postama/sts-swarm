from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BOUNCING_FLASK
from spire_rl.game.content.board_game.cards.bouncing_flask import UPGRADED


def test_bouncing_flask_hits_only_enemy_twice():
    state = new_game(deck=(BOUNCING_FLASK.key,), cards={BOUNCING_FLASK.key: BOUNCING_FLASK},
                     hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.energy) == (2, 1)


def test_upgraded_bouncing_flask_hits_three_times():
    assert BOUNCING_FLASK.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_poison == 3
