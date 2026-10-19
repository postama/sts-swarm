"""BGNeowReward's random colorless gain uses the physical colorless deck."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, Resource, Target, new_run
from spire_rl.game.neow import NeowOption
from spire_rl.game.run import _resolve_run_effect


def test_random_colorless_gain_rotates_then_removes_each_physical_copy():
    state = new_run((), {}, player_hp=10,
                    colorless_reward_deck=("BGBlind", "BGFinesse", "BGTrip"))
    effect = Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 2, Target.SELF)
    gained = _resolve_run_effect(state, effect)
    assert gained.deck == ("BGBlind", "BGFinesse")
    assert gained.colorless_reward_deck == ("BGTrip",)
    assert state.deck == ()
    assert state.colorless_reward_deck == ("BGBlind", "BGFinesse", "BGTrip")
    final = _resolve_run_effect(
        gained, Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 1, Target.SELF))
    assert final.deck[-1] == "BGTrip"
    assert final.colorless_reward_deck == ()


def test_random_colorless_effect_preserves_resource_and_count_for_model():
    effect = Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 2, Target.SELF)
    tokens = mechanic_tokens(NeowOption(None, (effect,)))
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(NeowOption(None, (effect,))).shape == (64,)
    with pytest.raises(ValueError, match="positive self-targeted count"):
        Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="positive self-targeted count"):
        Effect(EffectType.GAIN_RANDOM_COLORLESS_CARDS, 2, Target.ENEMY)
