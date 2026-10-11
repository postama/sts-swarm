import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, UseMiracle, legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import MIRACLES


def test_miracle_relic_starts_with_one_and_converts_it_to_energy():
    state = new_game(deck=(), relics=(MIRACLES,), enemy_attack=0)
    assert state.miracles == 1
    assert UseMiracle() in legal_actions(state)
    state.energy = 0
    converted = step(state, UseMiracle())
    assert (converted.energy, converted.miracles) == (1, 0)
    assert (state.energy, state.miracles) == (0, 1)


def test_miracles_pay_only_card_cost_shortfall_including_x():
    fixed = CardDefinition("fixed_miracle_test", 3, ())
    x_card = CardDefinition("x_miracle_test", -1, (
        Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),
    ))
    cards = {card.key: card for card in (fixed, x_card)}
    state = new_game(deck=(), cards=cards, relics=(MIRACLES,), enemy_attack=0)
    state.energy = 1
    state.miracles = 2
    state.hand = [fixed.key]
    paid = step(state, PlayCard(0))
    assert (paid.energy, paid.miracles) == (0, 0)
    state.hand = [x_card.key]
    assert PlayCard(0, x_energy=3) in legal_actions(state)
    x_paid = step(state, PlayCard(0, x_energy=3))
    assert (x_paid.block, x_paid.energy, x_paid.miracles) == (3, 0, 0)


def test_miracle_gain_caps_at_five_and_card_surplus_becomes_energy():
    card = CardDefinition("miracle_gain_test", 0, (
        Effect(EffectType.GAIN_MIRACLES, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_attack=0)
    state.energy = 0
    state.miracles = 4
    state.hand = [card.key]
    gained = step(state, PlayCard(0))
    assert (gained.miracles, gained.energy) == (5, 2)
    assert MIRACLES in gained.relics
    assert len(gained.relic_uses) == len(gained.relics)


def test_miracles_encode_resource_capacity_conversion_and_cost_payment():
    tokens = mechanic_tokens(MIRACLES)
    assert any(token.kind == 37 and token.resource == Resource.MIRACLES
               and token.amount == pytest.approx(math.log1p(5)) for token in tokens)
    assert any(token.kind == 83 and token.resource == Resource.CARD_COST
               for token in tokens)
    assert any(token.kind == 84 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES for token in tokens)
