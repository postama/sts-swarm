import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect, EffectType, PlayCard,
                           PutHandCardOnDrawTop, Resource, Target,
                           legal_actions, new_game, step)


CARD = CardDefinition("conditioned-return", 0, (
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    Effect(EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP, 1, Target.SELF,
           requires_nonempty_hand_before_effects=True),
))
CARDS = {key: CardDefinition(key, 0, ()) for key in ("held", "drawn")}
CARDS[CARD.key] = CARD


def test_initial_hand_condition_is_checked_before_draw():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CARD.key]
    state.draw_pile = ["drawn"]
    alone = step(state, PlayCard(0))
    assert alone.hand == ["drawn"]
    assert alone.pending_hand_to_draw_top == 0
    assert PutHandCardOnDrawTop(0) not in legal_actions(alone)
    state.hand = [CARD.key, "held"]
    with_hand = step(state, PlayCard(0))
    assert with_hand.hand == ["held", "drawn"]
    assert legal_actions(with_hand) == (PutHandCardOnDrawTop(0),
                                        PutHandCardOnDrawTop(1))
    assert with_hand.pending_hand_to_draw_top == 1


def test_initial_hand_condition_is_encoded_and_validated():
    tokens = mechanic_tokens(CARD)
    assert any(token.kind == 48 and token.resource == Resource.HAND_CARDS
               for token in tokens)
    with pytest.raises(ValueError, match="initial hand condition"):
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF,
               requires_nonempty_hand_before_effects=True)


@pytest.mark.parametrize("initial_hand,expected_choices", [((), 0), (("held",), 1)])
def test_initial_hand_condition_survives_a_choice_before_the_draw(
        initial_hand, expected_choices):
    card = CardDefinition("inspect-then-return", 0, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        *CARD.effects,
    ))
    state = new_game(deck=(), cards={**CARDS, card.key: card}, enemy_attack=0)
    state.hand = [card.key, *initial_hand]
    state.draw_pile = ["drawn"]

    pending = step(state, PlayCard(0))
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.hand == [*initial_hand, "drawn"]
    assert resolved.pending_hand_to_draw_top == expected_choices
