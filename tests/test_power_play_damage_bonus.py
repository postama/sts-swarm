import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step


def test_damage_bonus_counts_power_cards_before_their_effects_resolve():
    damage = Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
                    bonus_per_power_played=1)
    power = CardDefinition("test_power", 0, (damage,), power=True)
    state = new_game(deck=(power.key,), cards={power.key: power}, hand_size=1,
                     enemy_attack=0)
    first = step(state, PlayCard(0))
    assert first.powers_played_this_combat == 1
    assert first.enemy_hp == state.enemy_hp - 4
    assert state.powers_played_this_combat == 0
    first.hand = [power.key]
    second = step(first, PlayCard(0))
    assert second.powers_played_this_combat == 2
    assert second.enemy_hp == first.enemy_hp - 5


def test_power_play_bonus_has_distinct_numeric_encoding():
    plain = CardDefinition("plain", 0, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),))
    bonus = CardDefinition("bonus", 0, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
                                               bonus_per_power_played=1),))
    assert mechanic_tokens(plain) != mechanic_tokens(bonus)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(bonus).shape == (16,)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_per_power_played=1)
