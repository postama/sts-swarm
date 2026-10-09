import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, Resource, Target, new_game
from spire_rl.game.engine import _resolve


def test_shiv_conditional_block_requires_token_and_stacks_with_dexterity():
    state = new_game(deck=(), enemy_attack=0)
    state.player_dexterity = 1
    effect = Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, min_shivs=1)
    _resolve(state, effect, card_effect=True)
    assert state.block == 0
    state.shivs = 1
    _resolve(state, effect, card_effect=True)
    assert state.block == 2


def test_shiv_damage_bonus_applies_before_weak_and_vulnerable():
    state = new_game(deck=(), enemy_hp=20, enemy_attack=0)
    effect = Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, bonus_if_shivs=1)
    state.enemy_vulnerable = 1
    _resolve(state, effect, attack=True)
    assert state.enemy_hp == 18
    state.shivs = 1
    _resolve(state, effect, attack=True)
    assert (state.enemy_hp, state.shivs) == (14, 1)


def test_shiv_condition_and_bonus_have_numeric_model_inputs():
    card = CardDefinition("resource_condition", 0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, min_shivs=1),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, bonus_if_shivs=2),
    ))
    tokens = [token for token in mechanic_tokens(card) if token.effect_type]
    assert tokens[0].resource == Resource.SHIVS
    assert tokens[0].min_shivs == math.log1p(1)
    assert tokens[1].resource == Resource.SHIVS
    assert tokens[1].bonus_if_shivs == math.log1p(2)
    assert SemanticEntityEncoder()(card).shape == (64,)
    with pytest.raises(ValueError, match="Shiv bonus"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_if_shivs=1)
