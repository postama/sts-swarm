import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, EndTurn, Target, new_game, step


PAIN = CardDefinition("conditional-pain", 0, (), playable=False, end_turn_effects=(
    Effect(EffectType.LOSE_HP, 1, Target.SELF, max_hand_size=2),))
FILLER = CardDefinition("filler", 0, ())


def test_end_turn_hp_loss_checks_hand_size_before_discard_and_ignores_block():
    cards = {PAIN.key: PAIN, FILLER.key: FILLER}
    small = new_game(deck=(PAIN.key, FILLER.key), cards=cards, hand_size=2,
                     enemy_attack=0)
    small.block = 3
    after_small = step(small, EndTurn())
    assert after_small.player_hp == 29
    large = new_game(deck=(PAIN.key, FILLER.key, FILLER.key), cards=cards,
                     hand_size=3, enemy_attack=0)
    after_large = step(large, EndTurn())
    assert after_large.player_hp == 30


def test_hand_size_threshold_is_numeric_model_input():
    assert any(token.effect_type == EffectType.LOSE_HP and token.max_hand_size > 0
               for token in mechanic_tokens(PAIN))
    zero = Effect(EffectType.LOSE_HP, 1, Target.SELF, max_hand_size=0)
    unconditional = Effect(EffectType.LOSE_HP, 1, Target.SELF)
    from spire_rl.encoding.entity_encoder import _effect_token
    assert _effect_token(zero).hand_size_condition != _effect_token(unconditional).hand_size_condition
    with pytest.raises(ValueError):
        Effect(EffectType.LOSE_HP, 1, Target.SELF, max_hand_size=-1)
