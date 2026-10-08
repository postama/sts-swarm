import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Target,
                           legal_actions, new_game, step)


CHOOSE = CardDefinition("choose-exhaust-card", 1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF, min_chosen_cards=1),
))
FILLER = CardDefinition("choose-filler", 0, ())


def test_card_selects_exactly_one_remaining_hand_card():
    cards = {card.key: card for card in (CHOOSE, FILLER)}
    state = new_game(deck=(CHOOSE.key, FILLER.key, FILLER.key),
                     cards=cards, hand_size=3)
    card_index = state.hand.index(CHOOSE.key)
    assert PlayCard(card_index, hand_indices=(0,)) in legal_actions(state)
    assert PlayCard(card_index) not in legal_actions(state)
    result = step(state, PlayCard(card_index, hand_indices=(0,)))
    assert result.block == 1
    assert result.exhaust_pile == [FILLER.key]
    assert result.hand == [FILLER.key]


def test_card_can_play_when_no_other_hand_card_exists():
    cards = {card.key: card for card in (CHOOSE, FILLER)}
    state = new_game(deck=(CHOOSE.key,), cards=cards, hand_size=1)
    assert PlayCard(0) in legal_actions(state)
    result = step(state, PlayCard(0))
    assert result.exhaust_pile == []


def test_minimum_selection_count_is_model_input():
    tokens = mechanic_tokens(CHOOSE)
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               and token.min_chosen_cards > 0 for token in tokens)
    assert SemanticEntityEncoder()(CHOOSE).shape == (64,)
    with pytest.raises(ValueError):
        Effect(EffectType.EXHAUST_CHOSEN_CARDS, 1, Target.SELF,
               min_chosen_cards=2)
