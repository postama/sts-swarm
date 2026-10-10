import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Target, Trigger, UsePower,
                           legal_actions, new_game, step)
from spire_rl.game.definitions import DamageKind


POWER = PowerDefinition(
    "test-clickable-power", (),
    active_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
                           damage_kind=DamageKind.THORNS),),
    active_uses_per_turn=1, auto_activate_at_end_turn=True,
    active_scales_with_stacks=True,
)
CARD = CardDefinition("grant-clickable", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),), power=True)


def test_active_power_can_be_used_once_then_resets_next_turn():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=12, enemy_attack=0)
    state.hand = [CARD.key]
    powered = step(state, PlayCard(0))
    assert UsePower(POWER.key) in legal_actions(powered)
    used = step(powered, UsePower(POWER.key))
    assert (used.enemy_hp, used.power_uses_this_turn) == (10, {POWER.key: 1})
    assert UsePower(POWER.key) not in legal_actions(used)
    assert powered.enemy_hp == 12 and powered.power_uses_this_turn == {}
    next_turn = step(used, EndTurn())
    assert next_turn.enemy_hp == 10
    assert UsePower(POWER.key) in legal_actions(next_turn)


def test_active_power_auto_activates_if_unused_and_encodes_timing():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=12, enemy_attack=0)
    state.hand = [CARD.key]
    powered = step(state, PlayCard(0))
    next_turn = step(powered, EndTurn())
    assert next_turn.enemy_hp == 10
    assert UsePower(POWER.key) in legal_actions(next_turn)
    tokens = mechanic_tokens(POWER)
    assert any(token.trigger == Trigger.POWER_ACTIVATE for token in tokens)
    assert any(token.kind == 45 and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 46 and token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.kind == 25 for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)([POWER]).shape == (1, 16)


def test_active_power_requires_use_limit():
    with pytest.raises(ValueError):
        PowerDefinition("unlimited", (), active_effects=POWER.active_effects)
