from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import TWIN_STRIKE
from spire_rl.game.content.board_game.cards.twin_strike import UPGRADED


def test_twin_strike_hits_twice_and_strength_applies_per_hit():
    state = new_game(deck=(TWIN_STRIKE.key,), cards={TWIN_STRIKE.key: TWIN_STRIKE}, hand_size=1)
    state.player_strength = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (26, 2)


def test_upgraded_twin_strike_hits_twice_for_two():
    assert TWIN_STRIKE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 26
