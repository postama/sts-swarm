import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, legal_actions, new_game, step)


FINALE = CardDefinition("test-finale", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),
), requires_empty_draw_pile=True)
FILLER = CardDefinition("test-filler", 0, ())
CARDS = {card.key: card for card in (FINALE, FILLER)}


def test_empty_draw_pile_condition_controls_card_play():
    state = new_game(deck=(), cards=CARDS, enemy_hp=5, enemy_attack=0)
    state.hand = [FINALE.key]
    state.draw_pile = [FILLER.key]
    assert PlayCard(0) not in legal_actions(state)
    with pytest.raises(ValueError, match="illegal action"):
        step(state, PlayCard(0))
    state.draw_pile.clear()
    assert PlayCard(0) in legal_actions(state)
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 3


def test_empty_draw_pile_condition_has_semantic_token():
    tokens = mechanic_tokens(FINALE)
    assert any(token.kind == 36 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(FINALE).shape == (16,)
