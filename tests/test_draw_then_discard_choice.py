import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, DiscardCard, Effect, EffectType,
                           EndTurn, PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


DRAW_DISCARD = PowerDefinition(
    "test-draw-discard", (),
    (TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0,
                     (Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1,
                             Target.SELF),), scale_with_power_stacks=True),),
)
CARDS = {key: CardDefinition(key, 0, (), retain=(key == "held"))
         for key in ("held", "first", "second", "third")}


def test_stacked_draw_discard_waits_for_each_choice_before_next_draw():
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = ["held"]
    state.draw_pile = ["third", "second", "first"]
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=DRAW_DISCARD))
    pending = step(state, EndTurn())
    assert pending.hand == ["held", "first", "second"]
    assert pending.draw_pile == ["third"]
    assert (pending.pending_discard_count, pending.pending_draw_discard_choices) == (1, 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1), DiscardCard(2))

    next_choice = step(pending, DiscardCard(1))
    assert next_choice.hand == ["held", "second", "third"]
    assert next_choice.draw_pile == []
    assert (next_choice.pending_discard_count,
            next_choice.pending_draw_discard_choices) == (1, 0)
    finished = step(next_choice, DiscardCard(2))
    assert finished.hand == ["held", "second"]
    assert finished.discard_pile == ["first", "third"]
    assert finished.pending_discard_count == 0


def test_draw_discard_choice_encodes_shared_draw_and_discard_steps():
    tokens = mechanic_tokens(DRAW_DISCARD)
    effects = [token.effect_type for token in tokens if token.effect_type]
    assert effects == [EffectType.DRAW_THEN_DISCARD_CHOICE,
                       EffectType.DRAW_CARDS, EffectType.DISCARD_CHOSEN_HAND]
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.kind == 42 and token.resource == Resource.HAND_CARDS for token in tokens)
    assert SemanticEntityEncoder()(DRAW_DISCARD).shape == (64,)


def test_draw_discard_choice_requires_positive_self_targeted_repeats():
    with pytest.raises(ValueError, match="draw-then-discard"):
        Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 0, Target.SELF)
    with pytest.raises(ValueError, match="draw-then-discard"):
        Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1, Target.ENEMY)
