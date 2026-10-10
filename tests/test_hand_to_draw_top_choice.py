import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PutHandCardOnDrawTop, Resource, Target,
                           legal_actions, new_game, step)


CARD = CardDefinition("draw-then-put", 0, (
    Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 1, Target.SELF),
))
CARDS = {key: CardDefinition(key, 0, ()) for key in ("held", "first", "second")}
CARDS[CARD.key] = CARD


def test_hand_to_draw_top_choice_occurs_after_draw():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CARD.key, "held"]
    state.draw_pile = ["second", "first"]
    pending = step(state, PlayCard(0))
    assert pending.hand == ["held", "first", "second"]
    assert legal_actions(pending) == tuple(PutHandCardOnDrawTop(i) for i in range(3))
    selected = step(pending, PutHandCardOnDrawTop(1))
    assert selected.hand == ["held", "second"]
    assert selected.draw_pile == ["first"]
    assert selected.pending_hand_to_draw_top == 0
    assert pending.hand == ["held", "first", "second"]
    assert pending.draw_pile == []


def test_empty_hand_skips_choice_and_encoder_marks_source_and_destination():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CARD.key]
    result = step(state, PlayCard(0))
    assert result.pending_hand_to_draw_top == 0
    assert not any(isinstance(action, PutHandCardOnDrawTop)
                   for action in legal_actions(result))
    tokens = mechanic_tokens(CARD)
    assert any(token.effect_type == EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP
               and token.resource == Resource.HAND_CARDS for token in tokens)
    assert any(token.kind == 47 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(CARD).shape == (16,)


def test_hand_to_draw_top_effect_validation():
    with pytest.raises(ValueError):
        Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 0, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 1, Target.ENEMY)
