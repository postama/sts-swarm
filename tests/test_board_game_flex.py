from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import FLEX
from spire_rl.game.content.board_game.cards.flex import UPGRADED


def test_flex_grants_temporary_strength_and_exhausts():
    state = new_game(deck=(FLEX.key,), cards={FLEX.key: FLEX}, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.player_strength, played.temporary_strength, played.exhaust_pile) == (1, 1, [FLEX.key])
    expired = step(played, EndTurn())
    assert (expired.player_strength, expired.temporary_strength) == (0, 0)


def test_upgraded_flex_does_not_exhaust():
    assert FLEX.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.discard_pile == [UPGRADED.key]
