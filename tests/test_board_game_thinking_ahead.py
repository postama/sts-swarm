import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, PlayCard,
                           PutHandCardOnDrawTop, Resource,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, THINKING_AHEAD


@pytest.mark.parametrize("card,draw", ((THINKING_AHEAD, 2),
                                       (THINKING_AHEAD.upgrade, 3)))
def test_thinking_ahead_with_prior_hand_draws_then_selects_return(card, draw):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.SKILL
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, "BGStrike_R"]
    state.draw_pile = ["BGDefend_R"] * draw
    pending = step(state, PlayCard(0))
    assert pending.energy == state.energy
    assert pending.exhaust_pile == [card.key]
    assert pending.hand == ["BGStrike_R"] + ["BGDefend_R"] * draw
    assert legal_actions(pending) == tuple(PutHandCardOnDrawTop(i)
                                            for i in range(draw + 1))
    returned = step(pending, PutHandCardOnDrawTop(0))
    assert returned.draw_pile == ["BGStrike_R"]
    assert returned.hand == ["BGDefend_R"] * draw


@pytest.mark.parametrize("card,draw", ((THINKING_AHEAD, 2),
                                       (THINKING_AHEAD.upgrade, 3)))
def test_thinking_ahead_alone_skips_queued_return(card, draw):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGDefend_R"] * draw
    after = step(state, PlayCard(0))
    assert after.hand == ["BGDefend_R"] * draw
    assert after.pending_hand_to_draw_top == 0
    assert not any(isinstance(action, PutHandCardOnDrawTop)
                   for action in legal_actions(after))
    tokens = mechanic_tokens(card)
    effects = [token for token in tokens if token.effect_type]
    assert [token.effect_type for token in effects] == [
        EffectType.DRAW_CARDS, EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP]
    assert effects[0].amount == math.log1p(draw)
    assert effects[1].resource == Resource.HAND_CARDS
    assert any(token.kind == 48 and token.resource == Resource.HAND_CARDS
               for token in tokens)


def test_thinking_ahead_can_return_a_newly_drawn_card_to_top():
    state = new_game(deck=(), cards=CARDS)
    state.hand = [THINKING_AHEAD.key, "BGStrike_R"]
    state.draw_pile = ["BGDefend_R", "BGInjury"]
    pending = step(state, PlayCard(0))
    assert pending.hand == ["BGStrike_R", "BGInjury", "BGDefend_R"]
    returned = step(pending, PutHandCardOnDrawTop(1))
    assert returned.hand == ["BGStrike_R", "BGDefend_R"]
    assert returned.draw_pile == ["BGInjury"]
