import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseDrawPileCards, EffectType,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SEEK


@pytest.mark.parametrize("card,count", ((SEEK, 1), (SEEK.upgrade, 2)))
def test_seek_selects_from_draw_pile_then_shuffles(card, count):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.SKILL
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGStrike_B", "BGDefend_B", "BGZap", "BGClaw"]
    pending = step(state, PlayCard(0))
    assert pending.energy == state.energy
    assert pending.exhaust_pile == [card.key]
    assert pending.draw_pile == state.draw_pile
    assert pending.pending_draw_shuffle
    assert ChooseDrawPileCards(tuple(range(count))) in legal_actions(pending)
    chosen = step(pending, ChooseDrawPileCards(tuple(range(count))))
    assert chosen.hand == state.draw_pile[:count]
    assert sorted(chosen.draw_pile) == sorted(state.draw_pile[count:])
    assert not chosen.pending_draw_shuffle


@pytest.mark.parametrize("card,count", ((SEEK, 1), (SEEK.upgrade, 2)))
def test_seek_takes_available_cards_when_pile_is_short(card, count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGStrike_B"] * count
    after = step(state, PlayCard(0))
    assert after.hand == ["BGStrike_B"] * count
    assert after.draw_pile == []
    assert after.pending_draw_search_count == 0
    tokens = mechanic_tokens(card)
    effects = [token for token in tokens if token.effect_type]
    assert [token.effect_type for token in effects] == [
        EffectType.SEARCH_DRAW_TO_HAND, EffectType.SHUFFLE_DRAW_PILE]
    assert effects[0].amount == math.log1p(count)
    assert effects[0].resource == Resource.DRAW_PILE_CARDS
    assert any(token.kind == 49 and token.resource == Resource.HAND_CARDS
               for token in tokens)


def test_upgraded_seek_takes_two_independent_nonadjacent_choices():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SEEK.upgrade.key]
    state.draw_pile = ["BGStrike_B", "BGDefend_B", "BGZap", "BGClaw"]

    pending = step(state, PlayCard(0))
    action = ChooseDrawPileCards((0, 2))
    assert action in legal_actions(pending)
    result = step(pending, action)

    assert result.hand == ["BGStrike_B", "BGZap"]
    assert sorted(result.draw_pile) == ["BGClaw", "BGDefend_B"]
    assert result.exhaust_pile == [SEEK.upgrade.key]
