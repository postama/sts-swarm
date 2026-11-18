import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, PlayCard, Resource, Target, legal_actions, new_game, step
from spire_rl.game.content.board_game.orbs import LIGHTNING


X_CARD = CardDefinition("test-x", -1, (
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING,
           x_repeat_per_energy=1),))
X_PLUS = CardDefinition("test-x+", -1, (
    Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING,
           x_repeat_per_energy=1, x_bonus_repeats=1),))


def test_x_cost_legal_actions_spend_chosen_energy_and_repeat_effect():
    state = new_game(deck=(X_CARD.key,), cards={X_CARD.key: X_CARD}, hand_size=1)
    assert legal_actions(state) == (
        PlayCard(0, x_energy=0), PlayCard(0, x_energy=1),
        PlayCard(0, x_energy=2), PlayCard(0, x_energy=3),
        EndTurn(),
    )
    zero = step(state, PlayCard(0, x_energy=0))
    two = step(state, PlayCard(0, x_energy=2))
    assert (zero.energy, len(zero.orbs)) == (3, 0)
    assert (two.energy, len(two.orbs)) == (1, 2)
    assert (state.energy, len(state.orbs)) == (3, 0)


def test_x_bonus_and_minimum_energy_are_distinct():
    card = CardDefinition("x-min", -1, X_PLUS.effects, min_x_energy=1)
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    assert PlayCard(0, x_energy=0) not in legal_actions(state)
    assert PlayCard(0, x_energy=1) in legal_actions(state)
    spent = step(state, PlayCard(0, x_energy=1))
    assert (spent.energy, len(spent.orbs)) == (2, 2)


def test_x_cost_and_repetition_are_numeric_encoder_inputs():
    tokens = mechanic_tokens(X_PLUS)
    assert any(token.kind == 24 for token in tokens)
    assert any(token.x_repeat_per_energy > 0 and token.x_bonus_repeats > 0
               for token in tokens)
    with pytest.raises(ValueError):
        CardDefinition("invalid", -2, ())


def test_x_amount_scaling_is_distinct_from_repeating_a_block_gain():
    scaled = CardDefinition("scaled", -1, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, x_amount_per_energy=2),))
    state = new_game(deck=(scaled.key,), cards={scaled.key: scaled}, hand_size=1)
    state.player_dexterity = 2
    after = step(state, PlayCard(0, x_energy=2))
    assert (after.block, after.energy) == (7, 1)
    tokens = mechanic_tokens(scaled)
    assert any(token.x_amount_per_energy > 0 and token.x_repeat_per_energy == 0
               for token in tokens)
    relation = next(token for token in tokens if token.kind == 85)
    assert (relation.effect_type, relation.target, relation.resource) == (
        EffectType.GAIN_BLOCK, Target.SELF, Resource.ENERGY)
    assert relation.amount == pytest.approx(math.log1p(2))
    assert not any(token.kind == 86 for token in tokens)


def test_energy_repetition_shares_the_resource_repeat_relation():
    card = CardDefinition("repeat-damage", -1, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.CHOSEN_ENEMY,
               x_repeat_per_energy=2, x_bonus_repeats=1),
    ))
    tokens = mechanic_tokens(card)
    relation = next(token for token in tokens if token.kind == 86)
    assert (relation.effect_type, relation.target, relation.resource) == (
        EffectType.DEAL_DAMAGE, Target.CHOSEN_ENEMY, Resource.ENERGY)
    assert relation.amount == pytest.approx(math.log1p(2))
    assert any(token.x_bonus_repeats == pytest.approx(math.log1p(1))
               for token in tokens)
    assert not any(token.kind == 85 for token in tokens)
