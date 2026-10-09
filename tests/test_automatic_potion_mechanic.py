import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, PotionDefinition, Target, Trigger,
                           TriggeredEffect, UsePotion, legal_actions, new_game)
from spire_rl.game.engine import _resolve


REVIVE = PotionDefinition("test-fatal-damage-potion", (), (
    TriggeredEffect(Trigger.PLAYER_FATAL_DAMAGE, 1.0, (
        Effect(EffectType.HEAL, 2, Target.SELF),
    )),
))


def test_automatic_potion_consumes_on_first_fatal_damage_hit_only():
    state = new_game(deck=(), potions=(REVIVE,), enemy_attack=0)
    state.player_hp = 1
    assert UsePotion(0) not in legal_actions(state)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER), attack=True)
    assert (state.player_hp, state.potions) == (2, [])
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER), attack=True)
    assert state.player_hp == 0


def test_automatic_potion_does_not_trigger_on_blocked_damage_or_hp_loss():
    state = new_game(deck=(), potions=(REVIVE,), enemy_attack=0)
    state.player_hp = 1
    state.block = 2
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER), attack=True)
    assert (state.player_hp, state.potions) == (1, [REVIVE])
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert (state.player_hp, state.potions) == (0, [REVIVE])


def test_automatic_potion_encodes_trigger_and_healing():
    tokens = mechanic_tokens(REVIVE)
    assert any(token.trigger == Trigger.PLAYER_FATAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.HEAL and token.amount for token in tokens)
    with pytest.raises(ValueError):
        PotionDefinition("empty", ())
