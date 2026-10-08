import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


DAMAGE = CardDefinition("exhaust-pile-damage", 1, (
    Effect(EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE, 0, Target.ENEMY),
))
FILLER = CardDefinition("exhaust-pile-filler", 0, ())


def test_exhaust_pile_damage_uses_current_count_and_attack_modifiers():
    cards = {card.key: card for card in (DAMAGE, FILLER)}
    state = new_game(deck=(DAMAGE.key, FILLER.key), cards=cards, hand_size=2)
    state.hand = [DAMAGE.key]
    state.exhaust_pile = [FILLER.key, FILLER.key]
    state.player_strength = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 6
    assert result.enemy_vulnerable == 0
    assert state.exhaust_pile == [FILLER.key, FILLER.key]


def test_exhaust_pile_damage_is_a_typed_model_input():
    token = next(token for token in mechanic_tokens(DAMAGE) if token.effect_type)
    assert token.effect_type == EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE
    assert token.resource == Resource.EXHAUST_PILE_CARDS
    assert token.strength_multiplier > 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(DAMAGE).shape == (16,)


def test_exhaust_pile_damage_rejects_self_target():
    with pytest.raises(ValueError, match="Exhaust-pile damage"):
        Effect(EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE, 0, Target.SELF)
