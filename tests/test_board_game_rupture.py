from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import RUPTURE
from spire_rl.game.content.board_game.cards.rupture import UPGRADED


def test_rupture_loses_hp_and_grants_strength():
    state = new_game(deck=(RUPTURE.key,), cards={RUPTURE.key: RUPTURE}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.player_strength, result.energy) == (29, 1, 2)


def test_upgraded_rupture_costs_zero():
    assert RUPTURE.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_hp, result.player_strength, result.energy) == (29, 1, 3)
