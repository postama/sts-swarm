import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.definitions import DamageKind, ScriptedEnemyMove


REACTIVE = CardDefinition(
    "intent-reactive", 0,
    (Effect(EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT, 3,
            Target.ALL_ENEMIES, damage_kind=DamageKind.THORNS),),
    card_kind=CardKind.SKILL,
)


def test_intended_multihit_resolves_separate_thorns_hits():
    enemy = EnemyDefinition("two-hits", 10, 0, scripted_moves=(
        ScriptedEnemyMove("double", (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
            Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        )),
    ))
    state = new_game(deck=(), cards={REACTIVE.key: REACTIVE}, enemy=enemy)
    state.hand = [REACTIVE.key]
    state.enemy_block = 1
    state.enemy_curl_up = 1
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.enemy_block, after.enemy_curl_up) == (6, 0, 0)
    assert after.player_hp == state.player_hp


def test_nonattacking_intent_does_not_take_reactive_damage():
    enemy = EnemyDefinition("defends", 10, 0, scripted_moves=(
        ScriptedEnemyMove("guard", (Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),)),
    ))
    state = new_game(deck=(), cards={REACTIVE.key: REACTIVE}, enemy=enemy)
    state.hand = [REACTIVE.key]
    after = step(state, PlayCard(0))
    assert after.enemy_hp == 10


def test_intended_hit_count_is_typed_model_input():
    token = next(token for token in mechanic_tokens(REACTIVE)
                 if token.effect_type == EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT)
    assert token.resource == Resource.ENEMY_INTENDED_HITS
    assert token.damage_kind == DamageKind.THORNS
    assert token.amount == math.log1p(3)
    assert SemanticEntityEncoder()(REACTIVE).shape == (64,)
    with pytest.raises(ValueError, match="intent-hit damage"):
        Effect(EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT, 1, Target.SELF)
