from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, DiscardCards, EffectType, EndTurn,
                           PlayCard, Resource, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PREPARED, REFLEX


@pytest.mark.parametrize("key,draw_count", (("BGReflex", 2), ("BGReflex+", 3)))
def test_reflex_draws_when_manually_discarded(key, draw_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PREPARED.key, key]
    state.draw_pile = ["BGStrike_G"] * draw_count + ["BGDefend_G"]
    assert PlayCard(1) not in legal_actions(state)
    pending = step(state, PlayCard(0))
    assert pending.hand == [key, "BGDefend_G"]
    after = step(pending, DiscardCard(0))
    assert (after.hand, after.discard_pile) == (
        ["BGDefend_G"] + ["BGStrike_G"] * draw_count,
        [PREPARED.key, key])


def test_reflex_does_not_draw_when_discarded_at_end_of_turn():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [REFLEX.key]
    state.draw_pile = ["BGStrike_G", "BGStrike_G"]
    state.hand_size = 0
    after = step(state, EndTurn())
    assert after.hand == []
    assert after.draw_pile == ["BGStrike_G", "BGStrike_G"]


def test_reflex_is_registered_and_encodes_manual_discard_draw():
    assert CARDS[REFLEX.key] is REFLEX
    assert CARDS[REFLEX.upgrade.key] is REFLEX.upgrade
    for card, amount in ((REFLEX, 2), (REFLEX.upgrade, 3)):
        assert not card.playable
        assert card.on_manual_discard_effects[0].amount == amount
        tokens = mechanic_tokens(card)
        assert any(token.trigger == Trigger.MANUAL_DISCARD for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)


def test_discarding_two_reflex_cards_triggers_both_draws():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PREPARED.upgrade.key, REFLEX.key, REFLEX.key]
    state.draw_pile = ["BGStrike_G"] * 4 + ["BGDefend_G"] * 2
    pending = step(state, PlayCard(0))
    assert pending.hand == [REFLEX.key, REFLEX.key,
                            "BGDefend_G", "BGDefend_G"]
    result = step(pending, DiscardCards((0, 1)))
    assert result.hand == ["BGDefend_G"] * 2 + ["BGStrike_G"] * 4
    assert result.discard_pile == [PREPARED.upgrade.key, REFLEX.key, REFLEX.key]

    for card, amount in ((REFLEX, 2), (REFLEX.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.trigger == Trigger.MANUAL_DISCARD for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS and
                   token.resource == Resource.DRAW_PILE_CARDS and
                   token.amount == log1p(amount)
                   for token in tokens)
