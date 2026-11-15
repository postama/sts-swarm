import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PlayCard, Stance,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, CRESCENDO, INJURY, RUSHDOWN
from spire_rl.game.content.board_game.powers import RUSHDOWN as RUSHDOWN_POWER
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize(("card", "draw_count"), (
    (RUSHDOWN, 2), (RUSHDOWN.upgraded(), 3),
))
def test_rushdown_card_draws_when_subsequently_entering_wrath(card, draw_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, CRESCENDO.key]
    state.draw_pile = [INJURY.key] * 4
    powered = step(state, PlayCard(0))
    assert (powered.power_stacks[RUSHDOWN_POWER.key], powered.hand) == (
        draw_count, [CRESCENDO.key])
    entered = step(powered, PlayCard(0))
    assert (entered.stance, entered.hand) == (
        Stance.WRATH, [INJURY.key] * draw_count)


def test_rushdown_stacked_after_trigger_waits_until_next_turn():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, hand_size=1)
    state.hand = [RUSHDOWN.key, CRESCENDO.key, RUSHDOWN.upgraded().key]
    state.draw_pile = [INJURY.key] * 8
    first = step(state, PlayCard(0))
    entered = step(first, PlayCard(0))
    stacked = step(entered, PlayCard(0))
    assert (entered.hand, stacked.hand) == (
        [RUSHDOWN.upgraded().key, INJURY.key, INJURY.key],
        [INJURY.key, INJURY.key])
    assert stacked.power_stacks[RUSHDOWN_POWER.key] == 5
    next_turn = step(stacked, EndTurn())
    _resolve(next_turn, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                               stance=Stance.NEUTRAL))
    _resolve(next_turn, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                               stance=Stance.WRATH))
    assert next_turn.hand == [INJURY.key] * 6


def test_rushdown_card_encodes_nested_stance_trigger_and_draw():
    for card, stacks in ((RUSHDOWN, 2), (RUSHDOWN.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(stacks)
                   for token in tokens)
        assert any(token.trigger == Trigger.STANCE_CHANGED for token in tokens)
        assert any(token.kind == 80 and token.stance == Stance.WRATH
                   for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS
                   for token in tokens)
