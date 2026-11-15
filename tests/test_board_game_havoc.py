"""Havoc's drawn card is played free and exhausted unless it is a Power."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseAutoplayOrder, Effect,
                           EffectType, PlayCard, PlayQueuedCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, HAVOC, STRIKE_RED


POWER = CardDefinition("havoc_test_power", 2,
                       (Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),),
                       power=True, card_kind=CardKind.POWER)


@pytest.mark.parametrize("card,cost", ((HAVOC, 1), (HAVOC.upgrade, 0)))
def test_havoc_plays_drawn_attack_for_free_and_exhausts_it(card, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_RED.key]
    pending = step(state, PlayCard(0))
    assert pending.energy == 3 - cost
    assert pending.pending_autoplay_cards == (STRIKE_RED.key,)
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.enemy_hp == 19
    assert played.energy == 3 - cost
    assert played.exhaust_pile == [STRIKE_RED.key]
    assert played.discard_pile == [card.key]
    assert played.cards_played_this_turn == 2


def test_havoc_leaves_drawn_power_active():
    cards = {**CARDS, POWER.key: POWER}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = [POWER.key]
    chosen = step(step(state, PlayCard(0)), ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.block == 2
    assert played.active_powers == [POWER.key]
    assert played.exhaust_pile == []
    assert played.energy == 2


def test_havoc_plays_drawn_skill_free_then_exhausts_it():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = ["BGDefend_R"]

    pending = step(state, PlayCard(0))
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert played.block == 1
    assert played.energy == state.energy - 1
    assert played.exhaust_pile == ["BGDefend_R"]
    assert played.discard_pile == [HAVOC.key]


def test_havoc_with_empty_draw_pile_does_not_queue_a_play():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = []
    played = step(state, PlayCard(0))
    assert played.pending_autoplay_cards == ()
    assert played.autoplay_queue == ()
    assert played.discard_pile == [HAVOC.key]


def test_havoc_and_upgrade_are_registered_with_shared_mechanic_tokens():
    assert CARDS[HAVOC.key] is HAVOC
    assert CARDS[HAVOC.upgrade.key] is HAVOC.upgrade
    for card in (HAVOC, HAVOC.upgrade):
        tokens = mechanic_tokens(card)
        assert card.is_skill
        assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY
                   for token in tokens)
        assert any(token.kind == 98 and token.resource == Resource.DRAW_PILE_CARDS
                   for token in tokens)
        assert any(token.kind == 100 and token.resource == Resource.ENERGY
                   for token in tokens)
        assert any(token.kind == 101 and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)
