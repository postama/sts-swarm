from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, EffectType, Resource, Trigger, UseRelic, legal_actions, new_game, step
from spire_rl.game.content.board_game.relics import HOLY_WATER, RELICS


def test_holy_water_gains_one_energy_twice_per_combat():
    state = new_game(deck=(), relics=(HOLY_WATER,), enemy_attack=0)
    state.energy = 2
    assert UseRelic(0) in legal_actions(state)
    first = step(state, UseRelic(0))
    assert (first.energy, first.relic_uses) == (3, [1])
    assert UseRelic(0) in legal_actions(first)
    second = step(first, UseRelic(0))
    assert (second.energy, second.relic_uses) == (4, [2])
    assert UseRelic(0) not in legal_actions(second)


def test_holy_water_respects_shared_energy_cap():
    state = new_game(deck=(), relics=(HOLY_WATER,), enemy_attack=0)
    state.energy = 6
    result = step(state, UseRelic(0))
    assert (result.energy, result.relic_uses) == (6, [1])


def test_holy_water_use_limit_persists_across_turns():
    state = new_game(deck=(), relics=(HOLY_WATER,), enemy_attack=0)
    state = step(step(state, UseRelic(0)), EndTurn())
    assert (state.turn, state.relic_uses) == (2, [1])
    assert UseRelic(0) in legal_actions(state)
    state = step(state, UseRelic(0))
    assert UseRelic(0) not in legal_actions(state)


def test_holy_water_is_registered_and_encodes_energy_and_uses():
    assert RELICS[HOLY_WATER.key] is HOLY_WATER
    tokens = mechanic_tokens(HOLY_WATER)
    assert any(token.trigger == Trigger.RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY
               and token.resource == Resource.ENERGY and
               token.amount == log1p(1) for token in tokens)
    assert any(token.kind == 29 and token.amount == log1p(2)
               for token in tokens)
