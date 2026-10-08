import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


ATTACK = CardDefinition("defeat-reward-attack", 1, (
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.GAIN_ENERGY, 3, Target.SELF, requires_enemy_dead=True),
))


@pytest.mark.parametrize("hp,block,reward", [(5, 0, 3), (6, 0, 0), (5, 1, 0)])
def test_defeat_condition_checks_damage_after_block(hp, block, reward):
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK},
                     hand_size=1, enemy_hp=hp)
    state.hand = [ATTACK.key]
    state.enemy_block = block
    result = step(state, PlayCard(0))
    assert result.energy == state.energy - 1 + reward
    assert result.enemy_hp == max(0, hp - max(0, 5 - block))


def test_enemy_defeat_condition_is_typed_model_input():
    tokens = [t for t in mechanic_tokens(ATTACK) if t.effect_type]
    assert [t.effect_type for t in tokens] == [EffectType.DEAL_DAMAGE, EffectType.GAIN_ENERGY]
    assert tokens[1].enemy_defeat_condition == 1
    assert tokens[1].resource == Resource.ENEMY_HP
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(ATTACK).shape == (16,)
    with pytest.raises(ValueError, match="enemy defeat condition"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, requires_enemy_dead=True)
