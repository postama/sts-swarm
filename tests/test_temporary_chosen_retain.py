import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseRetainCards, Effect,
                           EffectType, EndTurn, PlayCard, PowerDefinition,
                           Resource, Target, Trigger, TriggeredEffect,
                           legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


POWER = PowerDefinition("temporary-retain", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0,
                    (Effect(EffectType.GAIN_TEMP_CHOSEN_RETAIN, 1, Target.SELF),),
                    scale_with_power_stacks=True),
), expires_after_end_turn=True)
CARD = CardDefinition("apply-temporary-retain", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True)
CARDS = {key: CardDefinition(key, 0, ()) for key in ("a", "b", "c")}
CARDS[CARD.key] = CARD


def test_temporary_retention_adds_to_permanent_limit_then_expires():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, hand_size=1)
    state.hand = [CARD.key, "a", "b", "c"]
    _resolve(state, Effect(EffectType.GAIN_CHOSEN_RETAIN, 1, Target.SELF))
    powered = step(state, PlayCard(0))
    assert powered.active_powers == [CARD.key]
    pending = step(powered, EndTurn())
    assert pending.pending_retain_choice
    assert pending.chosen_retain_capacity == 1
    assert pending.temporary_chosen_retain_capacity == 2
    assert ChooseRetainCards((0, 1, 2)) in legal_actions(pending)
    assert POWER.key not in pending.power_stacks
    assert powered.power_stacks[POWER.key] == 2
    assert pending.active_powers == []
    retained = step(pending, ChooseRetainCards((0, 1)))
    assert retained.hand[:2] == ["a", "b"]
    assert retained.retained_hand_indices == {0, 1}
    assert retained.temporary_chosen_retain_capacity == 0
    assert retained.chosen_retain_capacity == 1
    later = step(retained, EndTurn())
    assert later.pending_retain_choice
    assert ChooseRetainCards((0, 1)) not in legal_actions(later)


def test_temporary_retain_expires_without_a_hand_choice():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [CARD.key]
    powered = step(state, PlayCard(0))
    after = step(powered, EndTurn())
    assert not after.pending_retain_choice
    assert after.temporary_chosen_retain_capacity == 0
    assert POWER.key not in after.power_stacks
    assert after.active_powers == []


def test_temporary_retention_has_distinct_timing_and_expiry_tokens():
    tokens = mechanic_tokens(POWER)
    assert any(token.effect_type == EffectType.GAIN_TEMP_CHOSEN_RETAIN
               and token.resource == Resource.HAND_CARDS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 54 and token.trigger == Trigger.END_TURN
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(POWER).shape == (16,)
    with pytest.raises(ValueError, match="chosen retain"):
        Effect(EffectType.GAIN_TEMP_CHOSEN_RETAIN, 0, Target.SELF)
