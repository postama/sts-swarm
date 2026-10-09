import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCard, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


BLOCK = CardDefinition("conditional-block", 0, (
    Effect(EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN, 1, Target.SELF),
))
DISCARD = CardDefinition("discard-for-block", 0, (
    Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF),
))
FILLER = CardDefinition("filler-for-block", 0, ())
CARDS = {card.key: card for card in (BLOCK, DISCARD, FILLER)}


def test_conditional_block_uses_discard_count_and_dexterity():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BLOCK.key]
    assert step(state, PlayCard(0)).block == 0

    ready = new_game(deck=(), cards=CARDS, enemy_attack=0)
    ready.hand = [DISCARD.key, FILLER.key, BLOCK.key]
    ready.player_dexterity = 1
    pending = step(ready, PlayCard(0))
    discarded = step(pending, DiscardCard(0))
    assert discarded.cards_discarded_this_turn == 1
    after = step(discarded, PlayCard(0))
    assert after.block == 2


def test_conditional_block_has_discard_resource_token():
    token = next(t for t in mechanic_tokens(BLOCK)
                 if t.effect_type == EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN)
    assert token.resource == Resource.CARDS_DISCARDED_THIS_TURN
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(BLOCK).shape == (16,)
    with pytest.raises(ValueError, match="discard-conditional Block"):
        Effect(EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN, 1, Target.ENEMY)
