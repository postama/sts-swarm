"""Omamori prevents every board-game Curse acquisition without depleting."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Resource, Trigger, new_run, obtain_card,
                           pay_relic)
from spire_rl.game.content.board_game.cards import CARDS, PARASITE, STRIKE_RED
from spire_rl.game.content.board_game.relics import OMAMORI, RELICS


def test_omamori_blocks_repeated_curses_but_allows_non_curse_cards():
    assert RELICS[OMAMORI.key] is OMAMORI
    state = new_run((), CARDS, player_hp=10, relics=(OMAMORI,))
    first = obtain_card(state, PARASITE)
    second = obtain_card(first, PARASITE)
    assert first.deck == second.deck == ()
    assert second.relics == (OMAMORI,)
    gained = obtain_card(second, STRIKE_RED)
    assert gained.deck == (STRIKE_RED.key,)


def test_omamori_is_a_typed_acquisition_rule():
    assert OMAMORI.prevent_card_obtain_kinds == (CardKind.CURSE,)
    assert OMAMORI.usable_as_payment is True
    tokens = mechanic_tokens(OMAMORI)
    assert any(token.kind == 148 and token.trigger == Trigger.CARD_OBTAIN_ATTEMPT
               and token.card_kind == CardKind.CURSE
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)


def test_omamori_prevention_ends_when_relic_is_paid_away():
    state = new_run((), CARDS, player_hp=10, relics=(OMAMORI,))
    state = obtain_card(state, PARASITE)
    assert state.deck == ()
    state = pay_relic(state, 0)
    state = obtain_card(state, PARASITE)
    assert state.deck == (PARASITE.key,)
