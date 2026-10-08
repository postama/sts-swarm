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
