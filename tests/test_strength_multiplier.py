import pytest

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_attack_strength_multiplier_applies_before_vulnerable():
    card = CardDefinition("heavy", 0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, strength_multiplier=3),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.player_strength = 2
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_strength) == (12, 2)


def test_strength_multiplier_is_encoded_and_only_valid_on_attacks():
    normal = CardDefinition("normal", 0, (Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),))
    scaled = CardDefinition("scaled", 0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY, strength_multiplier=3),
    ))
    assert mechanic_tokens(normal) != mechanic_tokens(scaled)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(scaled).shape == (16,)
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, strength_multiplier=3)
