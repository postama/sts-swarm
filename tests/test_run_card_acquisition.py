"""Run card acquisition honors typed relic prevention without consuming it."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, RelicDefinition, Resource,
                           Trigger, new_run, obtain_card)


CURSE = CardDefinition("test-curse", -1, (), playable=False,
                       card_kind=CardKind.CURSE)
STATUS = CardDefinition("test-status", -1, (), playable=False,
                        card_kind=CardKind.STATUS)
WARD = RelicDefinition("curse-ward", (),
                       prevent_card_obtain_kinds=(CardKind.CURSE,))


def test_prevented_curse_never_enters_master_deck():
    state = new_run((), {}, player_hp=10, relics=(WARD,))
    assert obtain_card(state, CURSE) is state
    assert obtain_card(state, CURSE).deck == ()
    assert state.cards == {}
    obtained_status = obtain_card(state, STATUS)
    assert obtained_status.deck == (STATUS.key,)
    assert obtained_status.cards[STATUS.key] is STATUS
    assert obtain_card(obtained_status, CURSE) is obtained_status
    assert obtained_status.relics == (WARD,)


def test_without_prevention_cards_are_added_as_individual_copies():
    state = new_run((), {}, player_hp=10)
    first = obtain_card(state, CURSE)
    second = obtain_card(first, CURSE)
    assert first.deck == (CURSE.key,)
    assert second.deck == (CURSE.key, CURSE.key)
    assert state.deck == ()


def test_acquisition_prevention_has_typed_semantic_input():
    tokens = mechanic_tokens(WARD)
    assert any(token.kind == 148 and token.trigger == Trigger.CARD_OBTAIN_ATTEMPT
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind == CardKind.CURSE for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(WARD).shape == (16,)


def test_conflicting_card_definition_and_duplicate_prevention_rejected():
    state = new_run((CURSE.key,), {CURSE.key: CURSE}, player_hp=10)
    replacement = CardDefinition(CURSE.key, 0, (), card_kind=CardKind.SKILL)
    with pytest.raises(ValueError):
        obtain_card(state, replacement)
    with pytest.raises(ValueError):
        RelicDefinition("duplicate-ward", (), prevent_card_obtain_kinds=(
            CardKind.CURSE, CardKind.CURSE))
