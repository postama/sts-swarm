import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


ATTACK = CardDefinition("poison-bonus-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, bonus_if_enemy_poisoned=2),
))


@pytest.mark.parametrize("poison,damage", [(0, 2), (1, 4), (5, 4)])
def test_poison_bonus_checks_presence_not_stack_count(poison, damage):
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK}, hand_size=1)
    state.hand = [ATTACK.key]
    state.enemy_poison = poison
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - damage


def test_poison_bonus_precedes_strength_and_vulnerable():
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK}, hand_size=1)
    state.hand = [ATTACK.key]
    state.enemy_poison = 1
    state.player_strength = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 10


def test_poison_bonus_is_typed_for_encoder():
    token = next(t for t in mechanic_tokens(ATTACK) if t.effect_type)
    assert token.resource == Resource.ENEMY_POISON
    assert token.bonus_if_enemy_poisoned > 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(ATTACK).shape == (16,)
    with pytest.raises(ValueError, match="Poison bonus"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_if_enemy_poisoned=2)
