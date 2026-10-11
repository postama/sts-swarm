import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Stance, new_game, step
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
