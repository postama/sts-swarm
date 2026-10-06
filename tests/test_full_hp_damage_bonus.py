import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_full_hp_bonus_applies_only_before_enemy_is_damaged():
    card = CardDefinition("backstab", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, bonus_if_enemy_full_hp=2),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    assert step(state, PlayCard(0)).enemy_hp == 26
    state.enemy_hp = 29
    assert step(state, PlayCard(0)).enemy_hp == 27


def test_full_hp_bonus_is_encoded_and_restricted_to_attacks():
    plain = CardDefinition("plain", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
    bonus = CardDefinition("bonus", 0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY, bonus_if_enemy_full_hp=2),
    ))
    assert mechanic_tokens(plain) != mechanic_tokens(bonus)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_if_enemy_full_hp=2)
