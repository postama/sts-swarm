"""Enemy on-hit effects can resolve after an Attack, including a killing hit."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.definitions import DamageKind, EnemyDefinition


RETALIATE = PowerDefinition("test-retaliate", (), (
    TriggeredEffect(Trigger.PLAYER_NORMAL_ATTACK, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, defer_to_action_end=True,
        replace_deferred_from_same_source=True),
))
ENEMY = EnemyDefinition("test-retaliating-enemy", 2, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=RETALIATE),
))
TWO_HITS = CardDefinition("test-two-hits", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
), card_kind=CardKind.ATTACK)


def test_retaliation_coalesces_two_hits_and_survives_killing_hit():
    state = new_game(deck=(), cards={TWO_HITS.key: TWO_HITS}, enemy=ENEMY,
                     player_hp=10)
    state.hand = [TWO_HITS.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_hp, result.winner) == (0, 8, "player")
    assert result.deferred_effects == []


def test_retaliation_timing_and_damage_kind_are_encoded():
    tokens = mechanic_tokens(RETALIATE)
    assert any(token.trigger == Trigger.PLAYER_NORMAL_ATTACK for token in tokens)
    assert any(token.kind == 40 for token in tokens)
    assert any(token.kind == 107 for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in tokens)
    assert SemanticEntityEncoder()(RETALIATE).shape == (64,)
