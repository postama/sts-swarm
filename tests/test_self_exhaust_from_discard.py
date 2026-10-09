import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCard, Effect, EffectType,
                           PlayCard, Resource, Target, legal_actions, new_game, step)


SELF_EXHAUSTING = CardDefinition("self-exhaust-discard", 0, (), playable=False,
                                 on_manual_discard_effects=(
                                     Effect(EffectType.EXHAUST_SELF_FROM_DISCARD, 0, Target.SELF),
                                 ))
DISCARD = CardDefinition("discard-self-exhaust", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
))
CARDS = {card.key: card for card in (SELF_EXHAUSTING, DISCARD)}


def test_manual_discard_moves_card_to_exhaust_zone():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [DISCARD.key, SELF_EXHAUSTING.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (DiscardCard(0),)
    after = step(pending, DiscardCard(0))
    assert (after.discard_pile, after.exhaust_pile) == (
        [DISCARD.key], [SELF_EXHAUSTING.key])


def test_self_exhaust_from_discard_is_typed_for_encoder():
    token = next(token for token in mechanic_tokens(SELF_EXHAUSTING)
                 if token.effect_type == EffectType.EXHAUST_SELF_FROM_DISCARD)
    assert (token.resource, token.target) == (Resource.DISCARD_PILE_CARDS, Target.SELF)
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(SELF_EXHAUSTING).shape == (16,)
    with pytest.raises(ValueError, match="self exhaust"):
        Effect(EffectType.EXHAUST_SELF_FROM_DISCARD, 1, Target.SELF)
