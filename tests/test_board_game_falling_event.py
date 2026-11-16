"""Falling removes one card from the three source-positioned previews."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ASCENDERS_BANE,
                                                    DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.events import EVENTS, FALLING


def _started(deck, *, seed=11):
    cards = {card.key: card for card in (ASCENDERS_BANE, DEFEND_RED, STRIKE_RED)}
    return start_event(enter_room(new_run(
        deck, cards, player_hp=10, event_seed=seed), RoomKind.EVENT), FALLING)


def test_three_revealed_positions_remove_exact_chosen_card():
    deck = (STRIKE_RED.key, DEFEND_RED.key, STRIKE_RED.key)
    started = _started(deck)
    assert available_event_options(started) == (
        "lose_third", "lose_second", "lose_first")
    for slot, key in ((2, "lose_third"), (1, "lose_second"), (0, "lose_first")):
        index = started.event_revealed_card_indices[slot]
        result = choose_event_option(started, key)
        assert result.deck == deck[:index] + deck[index + 1:]
        assert result.event_resolved


def test_empty_deck_or_lone_ascenders_bane_can_leave():
    empty = _started(())
    assert available_event_options(empty) == ("leave",)
    assert choose_event_option(empty, "leave").deck == ()
    bane = _started((ASCENDERS_BANE.key,))
    assert available_event_options(bane) == ("leave",)
    assert choose_event_option(bane, "leave").deck == (ASCENDERS_BANE.key,)
    one = _started((STRIKE_RED.key,))
    assert available_event_options(one) == ("lose_first",)


def test_ascenders_bane_preview_is_disabled_but_other_cards_can_be_lost():
    started = _started((ASCENDERS_BANE.key, STRIKE_RED.key, DEFEND_RED.key))
    options = ("lose_third", "lose_second", "lose_first")
    expected = tuple(option for slot, option in enumerate(options)
                     if started.deck[started.event_revealed_card_indices[2 - slot]]
                     != ASCENDERS_BANE.key)
    assert available_event_options(started) == expected
    assert "leave" not in expected
    for option in expected:
        result = choose_event_option(started, option)
        assert ASCENDERS_BANE.key in result.deck
        assert len(result.deck) == 2


def test_catalog_and_encoder_represent_reveal_and_card_loss():
    assert EVENTS[FALLING.key] is FALLING
    tokens = mechanic_tokens(FALLING)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert any(token.kind == 198 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_REVEALED_MASTER_DECK_CARD
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
