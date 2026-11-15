"""Enemy HP loss prevention is separate from damage prevention."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, PowerDefinition, Resource, Target, new_game
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("hp-loss-shield", (), negate_incoming_hp_loss=True)


def test_enemy_hp_loss_shield_stops_poison_but_not_damage():
    state = new_game(deck=(), enemy_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER))
    _resolve(state, Effect(EffectType.APPLY_POISON, 2, Target.ENEMY))
    _resolve(state, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_poison) == (10, 2)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY))
    assert state.enemy_hp == 7
    unprotected = new_game(deck=(), enemy_hp=10)
    _resolve(unprotected, Effect(EffectType.APPLY_POISON, 2, Target.ENEMY))
    _resolve(unprotected, Effect(EffectType.PROC_POISON, 0, Target.ENEMY))
    assert unprotected.enemy_hp == 8


def test_enemy_hp_loss_shield_exposes_poison_hp_relationship():
    token, = (token for token in mechanic_tokens(POWER) if token.kind == 315)
    assert (token.kind, token.effect_type, token.target, token.resource) == (
        315, EffectType.LOSE_HP, Target.ENEMY, Resource.ENEMY_HP)
