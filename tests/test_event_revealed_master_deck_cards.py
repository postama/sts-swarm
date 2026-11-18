"""Falling-style events reveal shuffled deck instances before a removal choice."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ASCENDERS_BANE,
                                                    DEFEND_RED, STRIKE_RED)


EVENT = EventDefinition("reveal probe", (
    EventOptionDefinition("slot_2", (
        Effect(EffectType.REMOVE_REVEALED_MASTER_DECK_CARD, 1, Target.SELF),
    ), revealed_card_slot=2),
    EventOptionDefinition("slot_1", (
        Effect(EffectType.REMOVE_REVEALED_MASTER_DECK_CARD, 1, Target.SELF),
    ), revealed_card_slot=1),
    EventOptionDefinition("slot_0", (
        Effect(EffectType.REMOVE_REVEALED_MASTER_DECK_CARD, 1, Target.SELF),
    ), revealed_card_slot=0),
    EventOptionDefinition("leave", only_if_no_revealed_cards=True),
), reveal_master_deck_cards=3)


def _started(deck, *, seed=7, bottled=frozenset()):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED, ASCENDERS_BANE)}
    room = enter_room(new_run(deck, cards, player_hp=10, event_seed=seed,
                              bottled_deck_indices=bottled), RoomKind.EVENT)
    return start_event(room, EVENT)


def test_reveal_is_seeded_and_choice_removes_the_revealed_instance():
    deck = (STRIKE_RED.key, STRIKE_RED.key, DEFEND_RED.key)
    started = _started(deck)
    assert started.event_revealed_card_indices == _started(deck).event_revealed_card_indices
    assert set(started.event_revealed_card_indices) == {0, 1, 2}
    assert available_event_options(started) == ("slot_2", "slot_1", "slot_0")
    chosen_index = started.event_revealed_card_indices[2]
    result = choose_event_option(started, "slot_2")
    assert result.deck == deck[:chosen_index] + deck[chosen_index + 1:]
    assert result.event_revealed_card_indices == ()
    assert started.deck == deck


def test_missing_slots_and_unpurgeable_bane_are_unavailable():
    one = _started((ASCENDERS_BANE.key,))
    assert available_event_options(one) == ("leave",)
    with pytest.raises(ValueError, match="removable revealed card"):
        choose_event_option(one, "slot_0")
    assert choose_event_option(one, "leave").deck == (ASCENDERS_BANE.key,)
    two = _started((ASCENDERS_BANE.key, STRIKE_RED.key))
    assert "slot_2" not in available_event_options(two)
    assert "leave" not in available_event_options(two)
    assert available_event_options(_started(())).count("leave") == 1


def test_revealed_slots_distinguish_bottled_and_removable_copies():
    deck = (STRIKE_RED.key, STRIKE_RED.key)
    state = _started(deck, bottled=frozenset({1}))
    free_slot = state.event_revealed_card_indices.index(0)
    bottled_slot = state.event_revealed_card_indices.index(1)
    assert available_event_options(state) == (f"slot_{free_slot}",)
    with pytest.raises(ValueError, match="removable revealed card"):
        choose_event_option(state, f"slot_{bottled_slot}")
    resolved = choose_event_option(state, f"slot_{free_slot}")
    assert resolved.deck == (STRIKE_RED.key,)
    assert resolved.bottled_deck_indices == frozenset({0})

    protected = _started(deck, bottled=frozenset({0, 1}))
    assert available_event_options(protected) == ("leave",)
    assert choose_event_option(protected, "leave").deck == deck


def test_event_tokens_expose_reveal_count_slot_and_removal():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 198 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert sum(token.kind == 199 for token in tokens) == 3
    assert any(token.effect_type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.kind == 200 for token in tokens)
