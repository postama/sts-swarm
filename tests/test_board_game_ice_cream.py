import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, Resource, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.relics import ICE_CREAM, RELICS
from spire_rl.game.definitions import ENERGY_CAP
from spire_rl.game.engine import _resolve


def test_ice_cream_retains_unused_energy_up_to_six():
    state = new_game(deck=(), relics=(ICE_CREAM,), enemy_attack=0)
    assert state.energy == 3
    state.energy = 2
    second = step(state, EndTurn())
    assert second.energy == 5
    third = step(second, EndTurn())
    assert third.energy == ENERGY_CAP
    assert state.energy == 2


def test_ice_cream_recharges_normally_after_all_energy_is_spent():
    state = new_game(deck=(), relics=(ICE_CREAM,), enemy_attack=0)
    state.energy = 0
    second = step(state, EndTurn())
    assert second.energy == second.max_energy == 3


def test_board_game_energy_cap_applies_to_direct_gain_with_ice_cream():
    state = new_game(deck=(), relics=(ICE_CREAM,), enemy_attack=0)
    state.energy = ENERGY_CAP
    _resolve(state, Effect(EffectType.GAIN_ENERGY, 1, Target.SELF))
    assert state.energy == ENERGY_CAP


def test_ice_cream_is_registered_and_encodes_energy_carryover():
    assert RELICS[ICE_CREAM.key] is ICE_CREAM
    token = next(t for t in mechanic_tokens(ICE_CREAM) if t.kind == 67)
    assert (token.trigger, token.resource, token.amount) == (
        Trigger.TURN_START, Resource.ENERGY, math.log1p(ENERGY_CAP))
