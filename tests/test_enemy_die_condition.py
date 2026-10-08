import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step


CONDITIONAL = CardDefinition("conditional-die", 1, (
    Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY, max_enemy_roll=3),
))


@pytest.mark.parametrize("roll,expected", [(0, 0), (1, 1), (3, 1), (4, 0), (6, 0)])
def test_enemy_die_condition_uses_current_visible_roll(roll, expected):
    state = new_game(deck=(CONDITIONAL.key,), cards={CONDITIONAL.key: CONDITIONAL}, hand_size=1)
    state.hand = [CONDITIONAL.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == expected


def test_enemy_die_threshold_is_typed_model_input():
    unconditional = Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY)
    conditional = CONDITIONAL.effects[0]
    token = next(t for t in mechanic_tokens(CONDITIONAL) if t.effect_type)
    assert token.enemy_roll_condition == 1
    assert token.max_enemy_roll > 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(CONDITIONAL).shape == (16,)
    assert conditional.max_enemy_roll != unconditional.max_enemy_roll
    with pytest.raises(ValueError, match="enemy die roll"):
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY, max_enemy_roll=7)


@pytest.mark.parametrize("roll,expected", [(0, 0), (1, 0), (3, 0), (4, 1), (6, 1)])
def test_minimum_enemy_die_condition(roll, expected):
    card = CardDefinition("high-roll", 1, (
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY, min_enemy_roll=4),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.hand = [card.key]
    state.enemy_roll = roll
    assert step(state, PlayCard(0)).enemy_weak == expected


def test_minimum_enemy_die_roll_is_encoded_and_validated():
    high = CardDefinition("high", 0, (
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY, min_enemy_roll=4),
    ))
    token = next(t for t in mechanic_tokens(high) if t.effect_type)
    assert token.enemy_roll_condition == 1
    assert token.min_enemy_roll > 0
    assert token.max_enemy_roll == 0
    with pytest.raises(ValueError, match="minimum enemy die roll"):
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY, min_enemy_roll=0)
    with pytest.raises(ValueError, match="range is empty"):
        Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY,
               min_enemy_roll=5, max_enemy_roll=3)
