import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, RelicDefinition, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.definitions import ENERGY_CAP


RETAIN = RelicDefinition("retain-unused-energy", (), retain_unused_energy=True)
GAIN = CardDefinition("gain-many-energy", 0, (
    Effect(EffectType.GAIN_ENERGY, 10, Target.SELF),
))
MULTIPLY = CardDefinition("multiply-energy", 0, (
    Effect(EffectType.MULTIPLY_ENERGY, 3, Target.SELF),
))


def test_energy_gains_and_multiplication_share_board_game_cap():
    for card in (GAIN, MULTIPLY):
        state = new_game(deck=(), cards={card.key: card}, enemy_attack=0)
        state.hand = [card.key]
        assert step(state, PlayCard(0)).energy == ENERGY_CAP


def test_unused_energy_carries_only_with_relic_and_caps_after_recharge():
    state = new_game(deck=(), enemy_attack=0, relics=(RETAIN,))
    assert state.energy == state.max_energy == 3
    state.energy = 2
    second = step(state, EndTurn())
    assert second.energy == 5
    third = step(second, EndTurn())
    assert third.energy == ENERGY_CAP
    plain = new_game(deck=(), enemy_attack=0)
    plain.energy = 2
    assert step(plain, EndTurn()).energy == plain.max_energy


def test_energy_carryover_and_cap_are_typed_model_inputs():
    token = next(t for t in mechanic_tokens(RETAIN) if t.kind == 67)
    assert token.trigger == Trigger.TURN_START
    assert token.resource == Resource.ENERGY
    assert token.amount == math.log1p(ENERGY_CAP)
