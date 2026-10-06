from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CATALYST
from spire_rl.game.content.board_game.cards.catalyst import UPGRADED


def test_catalyst_doubles_poison_then_exhausts():
    state = new_game(deck=(CATALYST.key,), cards={CATALYST.key: CATALYST}, hand_size=1)
    state.enemy_poison = 4
    result = step(state, PlayCard(0))
    assert (result.enemy_poison, result.exhaust_pile) == (8, [CATALYST.key])


def test_upgraded_catalyst_triples_poison():
    assert CATALYST.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.enemy_poison = 4
    assert step(state, PlayCard(0)).enemy_poison == 12
