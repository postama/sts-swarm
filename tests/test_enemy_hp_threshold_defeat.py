import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


JUDGE = CardDefinition("threshold-defeat-test", 0, (
    Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, 7, Target.ENEMY),
))


@pytest.mark.parametrize(("hp", "expected"), ((6, 0), (7, 0), (8, 8)))
def test_threshold_defeat_checks_current_hp_and_bypasses_block(hp, expected):
    state = new_game(deck=(JUDGE.key,), cards={JUDGE.key: JUDGE},
                     enemy_hp=hp, hand_size=1, enemy_attack=0)
    state.enemy_block = 20
    state.player_strength = 8
    state.player_weak = 2
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_block) == (expected, 20)
    assert result.winner == ("player" if expected == 0 else None)


def test_hp_threshold_is_encoded_and_validated():
    assert any(token.effect_type == EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST
               and token.resource == Resource.ENEMY_HP
               and token.amount > 0 for token in mechanic_tokens(JUDGE))
    with pytest.raises(ValueError, match="enemy HP threshold defeat"):
        Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, 0, Target.ENEMY)
    with pytest.raises(ValueError, match="enemy HP threshold defeat"):
        Effect(EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST, 7, Target.SELF)
