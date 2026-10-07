import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, Target, new_game, step


CURSE = CardDefinition("lose-block-test", 0, (), playable=False, end_turn_effects=(
    Effect(EffectType.LOSE_BLOCK, 1, Target.PLAYER),))


def test_end_turn_block_loss_changes_hp_damage_and_is_clamped():
    state = new_game(deck=(CURSE.key,), cards={CURSE.key: CURSE}, hand_size=1,
                     enemy_attack=2)
    state.block = 2
    after = step(state, EndTurn())
    assert after.player_hp == 29
    assert state.block == 2
    state.block = 0
    after_zero = step(state, EndTurn())
    assert after_zero.player_hp == 28


def test_block_loss_is_distinct_from_damage_and_encoded_numerically():
    tokens = mechanic_tokens(CURSE)
    assert any(token.effect_type == EffectType.LOSE_BLOCK
               and token.target == Target.PLAYER and token.amount > 0
               for token in tokens)
    with pytest.raises(ValueError):
        Effect(EffectType.LOSE_BLOCK, 1, Target.ENEMY)
