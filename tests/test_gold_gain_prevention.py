import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           RelicDefinition, Resource, Target, new_game, step)


GRANT_GOLD = CardDefinition("gold-test", 0, (
    Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
))
PREVENTION = RelicDefinition("prevent-gold-test", (), passive_effects=(
    Effect(EffectType.PREVENT_GOLD_GAIN, 0, Target.SELF),
))


def test_passive_gold_prevention_survives_state_cloning():
    state = new_game(deck=(GRANT_GOLD.key,), cards={GRANT_GOLD.key: GRANT_GOLD},
                     relics=(PREVENTION,), player_gold=3, hand_size=1)
    assert state.prevent_gold_gain
    assert state.clone().prevent_gold_gain
    result = step(state, PlayCard(0))
    assert (result.player_gold, state.player_gold) == (3, 3)


def test_prevention_has_typed_gold_resource():
    assert any(token.effect_type == EffectType.PREVENT_GOLD_GAIN
               and token.resource == Resource.PLAYER_GOLD
               for token in mechanic_tokens(PREVENTION))
    with pytest.raises(ValueError, match="Gold gain prevention"):
        Effect(EffectType.PREVENT_GOLD_GAIN, 1, Target.SELF)
