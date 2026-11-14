import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Stance, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_WATCHER, STUDY
from spire_rl.game.content.board_game.powers import STUDY as STUDY_POWER


@pytest.mark.parametrize(("card", "cost"), (
    (STUDY, 2), (STUDY.upgraded(), 1),
))
def test_study_card_applies_calm_draw_power(card, cost):
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 4
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[STUDY_POWER.key]) == (3 - cost, 2)
    assert card.effects[0].power is STUDY_POWER
    powered.stance = Stance.CALM
    next_turn = step(powered, EndTurn())
    assert len(next_turn.hand) == 3
    assert CARDS[card.key] is card
    tokens = mechanic_tokens(card)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)


def test_study_power_draws_fixed_two_only_at_calm_turn_start():
    card = STUDY.upgraded()
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = [card.key, card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 8
    stacked = step(step(state, PlayCard(0)), PlayCard(0))
    assert stacked.power_stacks[STUDY_POWER.key] == 4

    neutral = step(stacked, EndTurn())
    assert len(neutral.hand) == 1
    neutral.stance = Stance.CALM
    calm = step(neutral, EndTurn())
    assert len(calm.hand) == 3
    assert calm.power_stacks[STUDY_POWER.key] == 4

    tokens = mechanic_tokens(STUDY_POWER)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
    assert any(token.stance == Stance.CALM for token in tokens)
