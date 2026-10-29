import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PlayCard, Resource, Target, legal_actions,
                           new_game, step)


POWER = CardDefinition("cost-test-power", 0, (), power=True,
                       card_kind=CardKind.POWER)
DISCOUNTED = CardDefinition(
    "power-discounted", 3, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    cost_reduction_per_power_played=1,
)
IN_PLAY_DISCOUNTED = CardDefinition(
    "in-play-discounted", 2, (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    cost_reduction_per_power_in_play=1,
)


def test_power_play_reduces_cost_for_legality_and_spending_to_zero():
    cards = {card.key: card for card in (POWER, DISCOUNTED)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [POWER.key] * 3 + [DISCOUNTED.key]
    state.energy = 0
    assert PlayCard(3) not in legal_actions(state)
    for remaining_cost in (2, 1, 0):
        state = step(state, PlayCard(0))
        assert state.powers_played_this_combat == 3 - remaining_cost
        assert (PlayCard(len(state.hand) - 1) in legal_actions(state)) == (
            remaining_cost == 0
        )
    played = step(state, PlayCard(0))
    assert (played.energy, played.block) == (0, 1)
    assert DISCOUNTED.cost == 3


def test_power_discount_uses_existing_combat_counter_across_turns():
    state = new_game(deck=(), cards={DISCOUNTED.key: DISCOUNTED},
                     enemy_attack=0)
    state.hand = [DISCOUNTED.key]
    state.energy = 1
    state.powers_played_this_combat = 2
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert played.energy == 0
    assert state.energy == 1


def test_power_discount_is_typed_model_input():
    tokens = mechanic_tokens(DISCOUNTED)
    assert any(token.kind == 55 and
               token.resource == Resource.POWERS_PLAYED_THIS_COMBAT and
               token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(DISCOUNTED).shape == (64,)


def test_power_discount_requires_nonnegative_fixed_cost():
    with pytest.raises(ValueError, match="Power-play cost reduction"):
        CardDefinition("bad-x-cost", -1, (), cost_reduction_per_power_played=1)
    with pytest.raises(ValueError, match="Power-play cost reduction"):
        CardDefinition("negative-discount", 1, (),
                       cost_reduction_per_power_played=-1)


def test_in_play_power_discount_changes_when_power_leaves_play():
    cards = {card.key: card for card in (POWER, IN_PLAY_DISCOUNTED)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [POWER.key, IN_PLAY_DISCOUNTED.key]
    state.energy = 1
    assert PlayCard(1) not in legal_actions(state)
    powered = step(state, PlayCard(0))
    assert powered.active_powers == [POWER.key]
    assert PlayCard(0) in legal_actions(powered)
    powered.active_powers.clear()
    assert powered.powers_played_this_combat == 1
    assert PlayCard(0) not in legal_actions(powered)
    tokens = mechanic_tokens(IN_PLAY_DISCOUNTED)
    assert any(token.kind == 55
               and token.resource == Resource.PLAYER_POWERS_IN_PLAY
               and token.amount == math.log1p(1) for token in tokens)


def test_in_play_power_discount_requires_nonnegative_fixed_cost():
    with pytest.raises(ValueError, match="In-play Power cost reduction"):
        CardDefinition("bad-in-play-x", -1, (), cost_reduction_per_power_in_play=1)
    with pytest.raises(ValueError, match="In-play Power cost reduction"):
        CardDefinition("negative-in-play", 1, (),
                       cost_reduction_per_power_in_play=-1)
