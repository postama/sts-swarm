from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import SHOCKWAVE
from spire_rl.game.content.board_game.cards.shockwave import UPGRADED


def test_shockwave_applies_weak_and_vulnerable_then_exhausts():
    state = new_game(deck=(SHOCKWAVE.key,), cards={SHOCKWAVE.key: SHOCKWAVE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_weak, result.enemy_vulnerable, result.exhaust_pile) == (
        1, 1, [SHOCKWAVE.key]
    )


def test_upgraded_shockwave_applies_two_weak():
    assert SHOCKWAVE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_weak, result.enemy_vulnerable) == (2, 1)
