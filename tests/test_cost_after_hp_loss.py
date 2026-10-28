import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


CARD = CardDefinition(
    "conditional-cost", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    cost_if_player_lost_hp=2,
)


def test_actual_hp_loss_changes_legal_cost_and_spend_without_mutating_card():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=10, enemy_attack=0)
    state.hand = [CARD.key]
    assert PlayCard(0) in legal_actions(state)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER))
    assert (state.player_hp, state.player_lost_hp_this_combat) == (29, True)
    state.energy = 1
    assert PlayCard(0) not in legal_actions(state)
    state.energy = 2
    played = step(state, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, 8)
    assert CARD.cost == 0


def test_blocked_hit_and_healing_handle_hp_loss_history():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_attack=0)
    state.block = 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER))
    assert not state.player_lost_hp_this_combat
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert state.player_lost_hp_this_combat
    _resolve(state, Effect(EffectType.HEAL, 1, Target.SELF))
    assert state.player_hp == state.player_max_hp
    assert state.player_lost_hp_this_combat


def test_conditional_cost_is_typed_and_normalized_model_input():
    tokens = mechanic_tokens(CARD)
    assert Resource.PLAYER_HP_LOST_THIS_COMBAT != Resource.PLAYER_HP
    assert Resource.PLAYER_HP_LOST_THIS_COMBAT != Resource.PLAYER_HP_LOST_THIS_TURN
    assert any(token.kind == 41 and token.resource == Resource.PLAYER_HP_LOST_THIS_COMBAT and
               token.amount == math.log1p(2) for token in tokens)
    assert SemanticEntityEncoder()(CARD).shape == (64,)


def test_conditional_cost_rejects_negative_values():
    with pytest.raises(ValueError, match="conditional cost"):
        CardDefinition("bad", 0, (), cost_if_player_lost_hp=-1)
