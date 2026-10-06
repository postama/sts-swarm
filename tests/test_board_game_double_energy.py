from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import DOUBLE_ENERGY
from spire_rl.game.content.board_game.cards.double_energy import UPGRADED


def test_double_energy_doubles_energy_after_its_cost_and_exhausts():
    state = new_game(deck=(DOUBLE_ENERGY.key,),
                     cards={DOUBLE_ENERGY.key: DOUBLE_ENERGY}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.exhaust_pile) == (4, [DOUBLE_ENERGY.key])


def test_upgraded_double_energy_costs_zero():
    assert DOUBLE_ENERGY.upgraded() is UPGRADED
    state = new_game(deck=(UPGRADED.key,), cards={UPGRADED.key: UPGRADED}, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, result.exhaust_pile) == (6, [UPGRADED.key])
