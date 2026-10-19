"""Act-key rewards share one typed run effect and model input."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ActKey, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, Target, new_run)
from spire_rl.game.run import _resolve_run_effect
from spire_rl.game.run_map import EMERALD_KEY_REWARD_EFFECT


def test_typed_key_gain_is_idempotent_and_resource_aware():
    state = new_run((), {}, player_hp=10)
    gained = _resolve_run_effect(state, EMERALD_KEY_REWARD_EFFECT)
    assert gained.act_keys == frozenset({ActKey.EMERALD})
    assert state.act_keys == frozenset()
    assert _resolve_run_effect(gained, EMERALD_KEY_REWARD_EFFECT).act_keys == gained.act_keys
    event = EventDefinition("key probe", (EventOptionDefinition(
        "take", (EMERALD_KEY_REWARD_EFFECT,)),))
    tokens = mechanic_tokens(event)
    assert any(token.effect_type == EffectType.GAIN_ACT_KEY
               and token.resource == Resource.ACT_KEYS
               and token.act_key == ActKey.EMERALD
               and token.amount == math.log1p(1) for token in tokens)


def test_key_effect_rejects_missing_or_mistyped_key():
    with pytest.raises(ValueError, match="typed key"):
        Effect(EffectType.GAIN_ACT_KEY, 1, Target.SELF)
    with pytest.raises(ValueError, match="typed key"):
        Effect(EffectType.GAIN_ACT_KEY, 2, Target.SELF, act_key=ActKey.RUBY)
    with pytest.raises(ValueError, match="typed key"):
        Effect(EffectType.GAIN_ACT_KEY, 1, Target.ENEMY, act_key=ActKey.RUBY)
    with pytest.raises(ValueError, match="only valid"):
        Effect(EffectType.HEAL, 1, Target.SELF, act_key=ActKey.RUBY)
