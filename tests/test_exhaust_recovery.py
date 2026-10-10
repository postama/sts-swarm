import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseExhaustCard, Effect,
                           EffectType, IllegalAction, PlayCard, Resource, Target,
                           legal_actions, new_game, step)


RECOVERY = CardDefinition("recover", 0, (
    Effect(EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND, 1, Target.SELF),
), exhaust=True, recoverable_from_exhaust=False)
CARDS = {key: CardDefinition(key, 0, ()) for key in ("first", "second")}
CARDS[RECOVERY.key] = RECOVERY


def test_exhaust_recovery_chooses_only_eligible_cards():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECOVERY.key]
    state.exhaust_pile = ["first", RECOVERY.key, "second"]
    pending = step(state, PlayCard(0))
    assert pending.exhaust_pile == ["first", RECOVERY.key, "second", RECOVERY.key]
    assert legal_actions(pending) == (ChooseExhaustCard(0), ChooseExhaustCard(2))
    with pytest.raises(IllegalAction):
        step(pending, ChooseExhaustCard(1))
    chosen = step(pending, ChooseExhaustCard(2))
    assert chosen.hand == ["second"]
    assert chosen.exhaust_pile == ["first", RECOVERY.key, RECOVERY.key]
    assert not chosen.pending_exhaust_choice
    assert state.exhaust_pile == ["first", RECOVERY.key, "second"]


def test_single_eligible_card_returns_without_choice_and_empty_pile_is_safe():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [RECOVERY.key]
    state.exhaust_pile = ["first"]
    recovered = step(state, PlayCard(0))
    assert recovered.hand == ["first"]
    assert recovered.exhaust_pile == [RECOVERY.key]
    assert not recovered.pending_exhaust_choice
    state.exhaust_pile = []
    empty = step(state, PlayCard(0))
    assert empty.hand == [] and empty.exhaust_pile == [RECOVERY.key]
    assert not empty.pending_exhaust_choice


def test_exhaust_recovery_and_card_eligibility_are_semantic_inputs():
    tokens = mechanic_tokens(RECOVERY)
    assert any(token.effect_type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND
               and token.amount == math.log1p(1)
               and token.resource == Resource.EXHAUST_PILE_CARDS for token in tokens)
    assert any(token.kind == 51 and token.resource == Resource.HAND_CARDS
               for token in tokens)
    assert any(token.kind == 50 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(RECOVERY).shape == (16,)


def test_exhaust_recovery_requires_one_self_targeted_card():
    with pytest.raises(ValueError):
        Effect(EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND, 0, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND, 1, Target.ENEMY)
