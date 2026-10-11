import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


def test_gold_gain_uses_shared_effect_and_preserves_input_state():
    card = CardDefinition("grant-gold", 0, (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card},
                     player_gold=3, enemy_attack=0, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.player_gold, state.player_gold) == (5, 3)


def test_gold_gain_has_typed_model_resource_and_target():
    effect = Effect(EffectType.GAIN_GOLD, 2, Target.SELF)
    card = CardDefinition("grant-gold", 0, (effect,))
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.target == Target.SELF for token in mechanic_tokens(card))
    with pytest.raises(ValueError, match="Gold gain"):
        Effect(EffectType.GAIN_GOLD, 2, Target.ENEMY)
