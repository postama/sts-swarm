import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


SET_HP = CardDefinition("set-max-hp", 0, (
    Effect(EffectType.SET_MAX_HP, 6, Target.SELF),
    Effect(EffectType.HEAL, 3, Target.SELF),
))


@pytest.mark.parametrize(("hp", "max_hp", "expected"), (
    (9, 10, 6), (4, 8, 6), (3, 4, 6),
))
def test_setting_maximum_hp_clamps_current_hp_and_subsequent_healing(hp, max_hp, expected):
    state = new_game(deck=(SET_HP.key,), cards={SET_HP.key: SET_HP},
                     player_hp=hp, player_max_hp=max_hp,
                     enemy_attack=0, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.player_hp, played.player_max_hp) == (expected, 6)
    assert (state.player_hp, state.player_max_hp) == (hp, max_hp)


def test_maximum_hp_is_a_distinct_typed_model_resource():
    assert any(token.effect_type == EffectType.SET_MAX_HP
               and token.resource == Resource.PLAYER_MAX_HP
               for token in mechanic_tokens(SET_HP))
    with pytest.raises(ValueError, match="maximum HP setting"):
        Effect(EffectType.SET_MAX_HP, 0, Target.SELF)
    with pytest.raises(ValueError, match="maximum HP setting"):
        Effect(EffectType.SET_MAX_HP, 6, Target.ENEMY)
