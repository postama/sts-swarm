import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseDrawPileCards, Effect,
                           EffectType, IllegalAction, PlayCard, PowerDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("shuffle-block", (), (
    TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0,
                    (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),)),
))
SEARCH = CardDefinition("search", 0, (
    Effect(EffectType.SEARCH_DRAW_TO_HAND, 2, Target.SELF),
    Effect(EffectType.SHUFFLE_DRAW_PILE, 0, Target.SELF),
))
CARDS = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c", "d")}
CARDS[SEARCH.key] = SEARCH


def test_search_choice_precedes_shuffle_and_uses_exact_count():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SEARCH.key]
    state.draw_pile = ["a", "b", "c", "d"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, PlayCard(0))
    assert pending.pending_draw_search_count == 2
    assert pending.pending_draw_shuffle
    assert pending.block == 0
    assert pending.draw_pile == ["a", "b", "c", "d"]
    assert ChooseDrawPileCards((0, 2)) in legal_actions(pending)
    assert all(isinstance(action, ChooseDrawPileCards)
               and len(action.draw_indices) == 2 for action in legal_actions(pending))
    with pytest.raises(IllegalAction):
        step(pending, ChooseDrawPileCards((1,)))
    chosen = step(pending, ChooseDrawPileCards((0, 2)))
    assert chosen.hand == ["a", "c"]
    assert sorted(chosen.draw_pile) == ["b", "d"]
    assert chosen.block == 1
    assert (chosen.pending_draw_search_count, chosen.pending_draw_shuffle) == (0, False)
    assert pending.hand == [] and pending.block == 0


def test_search_takes_all_available_cards_then_shuffles():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SEARCH.key]
    state.draw_pile = ["a"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    after = step(state, PlayCard(0))
    assert after.hand == ["a"]
    assert after.draw_pile == []
    assert after.block == 1
    assert after.pending_draw_search_count == 0


def test_search_and_shuffle_are_distinct_model_inputs():
    tokens = mechanic_tokens(SEARCH)
    effects = [token for token in tokens if token.effect_type]
    assert [token.effect_type for token in effects] == [
        EffectType.SEARCH_DRAW_TO_HAND, EffectType.SHUFFLE_DRAW_PILE]
    assert effects[0].amount == math.log1p(2)
    assert effects[0].resource == Resource.DRAW_PILE_CARDS
    assert any(token.kind == 49 and token.resource == Resource.HAND_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(SEARCH).shape == (16,)


def test_search_and_shuffle_effect_validation():
    with pytest.raises(ValueError):
        Effect(EffectType.SEARCH_DRAW_TO_HAND, 0, Target.SELF)
    with pytest.raises(ValueError):
        Effect(EffectType.SHUFFLE_DRAW_PILE, 1, Target.SELF)
