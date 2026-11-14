"""Omniscience follows the board-game card and action source."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseDrawPileCardToPlayTwice,
                           EffectType, PlayCard, PlayQueuedCard, Resource,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_RED, INFLAME,
                                                    INJURY, OMNISCIENCE,
                                                    STRIKE_RED)


@pytest.mark.parametrize("card,cost", ((OMNISCIENCE, 3), (OMNISCIENCE.upgrade, 2)))
def test_omniscience_plays_a_chosen_attack_twice_and_exhausts_both_cards(card, cost):
    assert CARDS[card.key] is card
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_RED.key]
    pending = step(state, PlayCard(0))
    assert pending.energy == 3 - cost
    assert pending.exhaust_pile == [card.key]
    assert legal_actions(pending) == (ChooseDrawPileCardToPlayTwice(0),)
    chosen = step(pending, ChooseDrawPileCardToPlayTwice(0))
    first = step(chosen, PlayQueuedCard())
    played = step(first, PlayQueuedCard())
    assert played.enemy_hp == 18
    assert played.energy == 3 - cost
    assert played.exhaust_pile == [card.key, STRIKE_RED.key]
    assert played.discard_pile == []
    assert played.cards_played_this_turn == 3


def test_omniscience_empty_draw_pile_does_not_queue_a_card():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [OMNISCIENCE.key]
    after = step(state, PlayCard(0))
    assert after.exhaust_pile == [OMNISCIENCE.key]
    assert after.autoplay_queue == ()


def test_omniscience_cost_upgrade_and_semantic_effects():
    assert (OMNISCIENCE.cost, OMNISCIENCE.upgrade.cost) == (3, 2)
    for card in (OMNISCIENCE, OMNISCIENCE.upgrade):
        assert card.kind == CardKind.SKILL and card.exhaust
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.SEARCH_DRAW_TO_PLAY_TWICE, EffectType.SHUFFLE_DRAW_PILE]
        assert any(token.kind == 141 and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)


def test_omniscience_offers_skill_but_excludes_power_and_status():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [OMNISCIENCE.key]
    state.draw_pile = [INFLAME.key, DEFEND_RED.key, INJURY.key]

    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseDrawPileCardToPlayTwice(1),)

    chosen = step(pending, ChooseDrawPileCardToPlayTwice(1))
    assert set(chosen.draw_pile) == {INFLAME.key, INJURY.key}
    first = step(chosen, PlayQueuedCard())
    played = step(first, PlayQueuedCard())
    assert (played.block, played.energy) == (2, 0)
    assert played.exhaust_pile == [OMNISCIENCE.key, DEFEND_RED.key]
