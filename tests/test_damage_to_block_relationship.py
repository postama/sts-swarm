import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


WALLOP = CardDefinition("damage-to-block-test", 0, (
    Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY,
           gain_block_equal_enemy_hp_lost=True),
))


@pytest.mark.parametrize(("hp", "enemy_block", "expected_hp", "expected_block"), (
    (10, 0, 6, 4),
    (10, 2, 8, 2),
    (10, 4, 10, 0),
    (2, 0, 0, 2),
))
def test_block_equals_actual_enemy_hp_lost(hp, enemy_block,
                                             expected_hp, expected_block):
    state = new_game(deck=(WALLOP.key,), cards={WALLOP.key: WALLOP},
                     enemy_hp=hp, hand_size=1, enemy_attack=0)
    state.enemy_block = enemy_block
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block) == (expected_hp, expected_block)
    assert state.block == 0


def test_damage_to_block_relationship_is_encoded_and_validated():
    tokens = mechanic_tokens(WALLOP)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.kind == 71 and token.resource == Resource.PLAYER_BLOCK
               and token.target == Target.SELF for token in tokens)
    with pytest.raises(ValueError, match="damage-to-Block"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               gain_block_equal_enemy_hp_lost=True)
