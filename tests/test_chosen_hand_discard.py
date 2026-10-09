import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCard, DiscardCards, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, legal_actions, new_game, step)


DRAW_DISCARD = CardDefinition("draw-discard-test", 0, (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
))
FILLER = CardDefinition("filler", 0, ())
DRAWN = CardDefinition("drawn", 0, ())
CARDS = {card.key: card for card in (DRAW_DISCARD, FILLER, DRAWN)}


def test_discard_choice_occurs_after_draw_and_can_choose_drawn_card():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DRAW_DISCARD.key, FILLER.key]
    state.draw_pile = [DRAWN.key]
    pending = step(state, PlayCard(0))
    assert pending.hand == [FILLER.key, DRAWN.key]
    assert pending.pending_discard_count == 1
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    with pytest.raises(ValueError, match="illegal action"):
        step(pending, EndTurn())
    after = step(pending, DiscardCard(1))
    assert (after.hand, after.discard_pile, after.pending_discard_count) == (
        [FILLER.key], [DRAW_DISCARD.key, DRAWN.key], 0)
    assert pending.hand == [FILLER.key, DRAWN.key]


def test_discard_choice_works_when_draw_fails():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DRAW_DISCARD.key, FILLER.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (DiscardCard(0),)
    after = step(pending, DiscardCard(0))
    assert after.hand == []
    assert after.discard_pile == [DRAW_DISCARD.key, FILLER.key]


def test_chosen_hand_discard_is_typed_for_encoder():
    token = next(token for token in mechanic_tokens(DRAW_DISCARD)
                 if token.effect_type == EffectType.DISCARD_CHOSEN_HAND)
    assert (token.resource, token.target) == (Resource.HAND_CARDS, Target.SELF)
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(DRAW_DISCARD).shape == (16,)
    with pytest.raises(ValueError, match="chosen hand discard"):
        Effect(EffectType.DISCARD_CHOSEN_HAND, 0, Target.SELF)


def test_multiple_discards_are_selected_from_one_hand_snapshot():
    card = CardDefinition("discard-two", 0, (
        Effect(EffectType.DISCARD_CHOSEN_HAND, 2, Target.SELF),
    ))
    cards = {**CARDS, card.key: card}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [card.key, FILLER.key, DRAWN.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (DiscardCards((0, 1)),)
    with pytest.raises(ValueError, match="illegal action"):
        step(pending, DiscardCard(0))
    after = step(pending, DiscardCards((0, 1)))
    assert (after.hand, after.discard_pile, after.pending_discard_count) == (
        [], [card.key, FILLER.key, DRAWN.key], 0)
