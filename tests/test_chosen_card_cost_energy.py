import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, legal_actions, new_game, step)


EFFECT = Effect(EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY, 1, Target.SELF,
                min_chosen_cards=1)
RECYCLE_LIKE = CardDefinition("cost-energy-test", 1, (EFFECT,))
FIXED = CardDefinition("fixed-cost-choice", 2, ())
X_CARD = CardDefinition("x-cost-choice", -1, ())
CARDS = {card.key: card for card in (RECYCLE_LIKE, FIXED, X_CARD)}


def test_chosen_card_cost_energy_exhausts_selected_card_and_gains_its_cost():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECYCLE_LIKE.key, FIXED.key, X_CARD.key]
    state.energy = 2
    action = PlayCard(0, hand_indices=(0,))
    assert action in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)
    played = step(state, action)
    assert (played.energy, played.exhaust_pile, played.hand) == (
        3, [FIXED.key], [X_CARD.key]
    )
    assert state.hand == [RECYCLE_LIKE.key, FIXED.key, X_CARD.key]


def test_x_cost_choice_doubles_energy_after_playing_source_card():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECYCLE_LIKE.key, X_CARD.key]
    state.energy = 3
    played = step(state, PlayCard(0, hand_indices=(0,)))
    assert played.energy == 4
    assert played.exhaust_pile == [X_CARD.key]


def test_empty_hand_choice_is_a_noop():
    state = new_game(deck=(RECYCLE_LIKE.key,), cards=CARDS,
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.energy == state.energy - 1
    assert played.exhaust_pile == []


def test_cost_energy_uses_current_cost_and_runs_exhaust_trigger():
    triggered = CardDefinition(
        "cost-energy-trigger", 2, (),
        on_exhaust_effects=(Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
        cost_reduction_per_power_played=1,
    )
    cards = dict(CARDS)
    cards[triggered.key] = triggered
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [RECYCLE_LIKE.key, triggered.key]
    state.energy = 2
    state.powers_played_this_combat = 1
    played = step(state, PlayCard(0, hand_indices=(0,)))
    assert played.energy == 3  # 2 - 1 to play, +1 exhaust trigger, +1 cost


def test_temporarily_free_chosen_card_grants_no_cost_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECYCLE_LIKE.key, FIXED.key]
    state.free_hand_indices = {1}
    state.energy = 2
    played = step(state, PlayCard(0, hand_indices=(0,)))
    assert played.energy == 1


def test_cost_energy_relation_is_encoded_without_card_identity():
    tokens = mechanic_tokens(RECYCLE_LIKE)
    assert any(token.effect_type == EFFECT.type and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.kind == 56 and token.resource == Resource.CARD_COST and
               token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 57 and token.resource == Resource.ENERGY and
               token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder()(RECYCLE_LIKE).shape == (64,)


def test_cost_energy_effect_requires_exactly_one_chosen_card():
    with pytest.raises(ValueError, match="cost-energy exhaust"):
        Effect(EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY, 2, Target.SELF,
               min_chosen_cards=1)
