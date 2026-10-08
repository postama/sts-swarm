import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, PotionDefinition,
                           Resource, Target, UsePotion, legal_actions, new_game, step)


MOVE = CardDefinition("choose-discard-to-hand", 1, (
    Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF),
))
FILLER = CardDefinition("discard-choice-filler", 0, ())
OTHER = CardDefinition("discard-choice-other", 1, ())
CARDS = {card.key: card for card in (MOVE, FILLER, OTHER)}


def test_chosen_discard_moves_to_hand_and_other_cards_remain():
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [MOVE.key]
    state.discard_pile = [FILLER.key, OTHER.key]
    action = PlayCard(0, discard_index=1)
    assert action in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)
    result = step(state, action)
    assert result.hand == [OTHER.key]
    assert result.discard_pile == [FILLER.key, MOVE.key]


def test_empty_discard_allows_effect_to_do_nothing():
    state = new_game(deck=(MOVE.key,), cards=CARDS, hand_size=1)
    state.hand = [MOVE.key]
    assert PlayCard(0) in legal_actions(state)
    result = step(state, PlayCard(0))
    assert result.hand == []


def test_potion_can_use_same_visible_discard_choice():
    potion = PotionDefinition("return-discard", (
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF),
    ))
    state = new_game(deck=(FILLER.key, OTHER.key), cards=CARDS,
                     hand_size=2, potions=(potion,))
    state.discard_pile = [FILLER.key, OTHER.key]
    assert UsePotion(0, discard_index=0) in legal_actions(state)
    result = step(state, UsePotion(0, discard_index=0))
    assert FILLER.key in result.hand
    assert result.discard_pile == [OTHER.key]
    assert result.potions == []


def test_chosen_discard_to_hand_is_typed_for_encoder():
    token = next(t for t in mechanic_tokens(MOVE) if t.effect_type)
    assert token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(MOVE).shape == (16,)
    with pytest.raises(ValueError, match="chosen discard-to-hand"):
        Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 2, Target.SELF)
