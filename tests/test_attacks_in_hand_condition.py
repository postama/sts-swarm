import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, _effect_token
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step


DRAW = CardDefinition("draw-with-no-attacks", 0, (
    Effect(EffectType.DRAW_CARDS, 2, Target.SELF, max_attacks_in_hand=0),
))
ATTACK = CardDefinition("attack-in-hand", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
))
FILLER = CardDefinition("non-attack-in-hand", 0, ())
CARDS = {card.key: card for card in (DRAW, ATTACK, FILLER)}


def test_no_attack_hand_condition_counts_remaining_hand():
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [DRAW.key, FILLER.key]
    state.draw_pile = [ATTACK.key, FILLER.key]
    result = step(state, PlayCard(0))
    assert result.hand == [FILLER.key, FILLER.key, ATTACK.key]
    assert result.draw_pile == []


def test_attack_in_hand_suppresses_conditional_draw():
    state = new_game(deck=tuple(CARDS), cards=CARDS, hand_size=3)
    state.hand = [DRAW.key, ATTACK.key]
    state.draw_pile = [FILLER.key]
    result = step(state, PlayCard(0))
    assert result.hand == [ATTACK.key]
    assert result.draw_pile == [FILLER.key]


def test_attack_count_condition_is_typed_even_at_zero():
    conditional = DRAW.effects[0]
    ordinary = Effect(EffectType.DRAW_CARDS, 2, Target.SELF)
    assert _effect_token(conditional).attacks_in_hand_condition == 1
    assert _effect_token(ordinary).attacks_in_hand_condition == 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(DRAW).shape == (16,)
    with pytest.raises(ValueError, match="Attacks in hand"):
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF, max_attacks_in_hand=-1)
