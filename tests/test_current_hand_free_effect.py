import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, legal_actions, new_game, step)


WAIVE = CardDefinition("waive-current-hand", 0, (
    Effect(EffectType.MAKE_CURRENT_HAND_FREE, 0, Target.SELF),
))
EXPENSIVE = CardDefinition("expensive-in-hand", 2, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
RETURN = CardDefinition("return-card", 0, (
    Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF),
))
CARDS = {card.key: card for card in (WAIVE, EXPENSIVE, RETURN)}


def test_cost_waiver_applies_to_current_hand_not_later_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [WAIVE.key, EXPENSIVE.key, RETURN.key]
    state.discard_pile = [EXPENSIVE.key]
    state.energy = 0
    assert PlayCard(1) not in legal_actions(state)
    state = step(state, PlayCard(0))
    assert PlayCard(0) in legal_actions(state)
    state = step(state, PlayCard(1, discard_index=0))
    assert state.hand == [EXPENSIVE.key, EXPENSIVE.key]
    assert PlayCard(0) in legal_actions(state)
    assert PlayCard(1) not in legal_actions(state)
    state = step(state, PlayCard(0))
    assert (state.energy, state.block) == (0, 1)


def test_current_hand_cost_waiver_is_typed_and_encoded():
    token = next(t for t in mechanic_tokens(WAIVE)
                 if t.effect_type == EffectType.MAKE_CURRENT_HAND_FREE)
    assert token.resource == Resource.HAND_CARDS
    with pytest.raises(ValueError, match="current-hand"):
        Effect(EffectType.MAKE_CURRENT_HAND_FREE, 1, Target.SELF)
