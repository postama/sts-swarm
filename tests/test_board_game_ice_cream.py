from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import ICE_CREAM, RELICS
from spire_rl.game.definitions import ENERGY_CAP


def test_ice_cream_retains_unused_energy_up_to_six():
    state = new_game(deck=(), relics=(ICE_CREAM,), enemy_attack=0)
    assert state.energy == 3
    state.energy = 2
    second = step(state, EndTurn())
    assert second.energy == 5
    third = step(second, EndTurn())
    assert third.energy == ENERGY_CAP
    assert state.energy == 2


def test_ice_cream_is_registered_and_encodes_energy_carryover():
    assert RELICS[ICE_CREAM.key] is ICE_CREAM
    token = next(t for t in mechanic_tokens(ICE_CREAM) if t.kind == 67)
    assert (token.trigger, token.resource) == (Trigger.TURN_START, Resource.ENERGY)
