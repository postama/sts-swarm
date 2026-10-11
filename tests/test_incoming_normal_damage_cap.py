"""Per-hit damage caps operate after modifiers and before Block."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, new_game, step)
from spire_rl.game.definitions import DamageKind, EnemyDefinition
from spire_rl.game.engine import _resolve


CAP = PowerDefinition("test-incoming-cap", (), incoming_normal_damage_cap=1)
ENEMY = EnemyDefinition("test-capped-enemy", 10, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=CAP),))
TWO_HITS = CardDefinition("test-capped-two-hits", 0, (
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_each_normal_hit_is_capped_before_block_and_hp():
    state = new_game(deck=(), cards={TWO_HITS.key: TWO_HITS}, enemy=ENEMY)
    state.enemy_block = 1
    state.hand = [TWO_HITS.key]
    played = step(state, PlayCard(0))
    assert (played.enemy_block, played.enemy_hp) == (0, 9)


def test_thorns_bypasses_normal_damage_cap():
    state = new_game(deck=(), enemy=ENEMY)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY,
                           damage_kind=DamageKind.THORNS))
    assert state.enemy_hp == 7


def test_normal_damage_without_attack_card_is_capped_by_source_rule():
    state = new_game(deck=(), enemy=ENEMY)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert state.enemy_hp == 9


def test_cap_is_encoded_with_damage_kind_and_magnitude():
    tokens = mechanic_tokens(CAP)
    assert any(token.kind == 108 and token.damage_kind == DamageKind.NORMAL
               and token.amount > 0 for token in tokens)
    assert SemanticEntityEncoder()(CAP).shape == (64,)


def test_cap_must_be_positive():
    with pytest.raises(ValueError, match="damage cap"):
        PowerDefinition("bad-cap", (), incoming_normal_damage_cap=0)
