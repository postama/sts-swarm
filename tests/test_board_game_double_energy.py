import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, legal_actions,
                           new_game, step)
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


def test_double_energy_uses_energy_remaining_after_cost_and_zero_stays_zero():
    base = new_game(deck=(DOUBLE_ENERGY.key,),
                    cards={DOUBLE_ENERGY.key: DOUBLE_ENERGY}, hand_size=1)
    base.energy = 1
    assert step(base, PlayCard(0)).energy == 0
    base.energy = 0
    assert PlayCard(0) not in legal_actions(base)

    upgraded = new_game(deck=(UPGRADED.key,),
                        cards={UPGRADED.key: UPGRADED}, hand_size=1)
    upgraded.energy = 0
    assert PlayCard(0) in legal_actions(upgraded)
    assert step(upgraded, PlayCard(0)).energy == 0


def test_double_energy_encoder_exposes_energy_multiplier_and_exhaust():
    for card in (DOUBLE_ENERGY, UPGRADED):
        token = next(t for t in mechanic_tokens(card)
                     if t.effect_type == EffectType.MULTIPLY_ENERGY)
        assert token.resource == Resource.ENERGY
        assert token.amount == math.log1p(2)
        assert card.exhaust
