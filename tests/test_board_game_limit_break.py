from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import LIMIT_BREAK
from spire_rl.game.content.board_game.cards.limit_break import UPGRADED


def test_limit_break_doubles_strength_and_exhausts():
    state = new_game(deck=(LIMIT_BREAK.key,), cards={LIMIT_BREAK.key: LIMIT_BREAK}, hand_size=1)
    state.player_strength = 3
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.exhaust_pile) == (6, [LIMIT_BREAK.key])


def test_upgraded_limit_break_does_not_exhaust():
    assert LIMIT_BREAK.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    state.player_strength = 5
    result = step(state, PlayCard(0))
    assert (result.player_strength, result.discard_pile) == (8, [UPGRADED.key])
