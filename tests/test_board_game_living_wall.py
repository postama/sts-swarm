"""Living Wall's three choices reuse the shared deck transitions."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, ASCENDERS_BANE,
                                                     DEFEND_RED, INJURY,
                                                     STRIKE_RED)
from spire_rl.game.content.board_game.events import EVENTS, LIVING_WALL


def _started():
    cards = {card.key: card for card in
             (STRIKE_RED, DEFEND_RED, ASCENDERS_BANE)}
    room = enter_room(new_run((STRIKE_RED.key, DEFEND_RED.key,
                               ASCENDERS_BANE.key), cards, player_hp=10,
                              normal_reward_deck=(ANGER.key,),
                              reward_card_catalog={ANGER.key: ANGER}),
                      RoomKind.EVENT)
    return start_event(room, LIVING_WALL)


def test_forget_removes_selected_card_and_not_protected_bane():
    started = _started()
    assert available_event_options(started) == ("forget", "change", "grow")
    result = choose_event_option(started, "forget", remove_card_indices=(1,))
    assert result.deck == (STRIKE_RED.key, ASCENDERS_BANE.key)
    assert started.deck[1] == DEFEND_RED.key


def test_change_draws_one_physical_transform_reward():
    result = choose_event_option(_started(), "change",
                                 transform_card_indices=(0,))
    assert result.deck == (DEFEND_RED.key, ASCENDERS_BANE.key, ANGER.key)
    assert result.normal_reward_deck == ()


def test_change_excludes_purgeable_curses_but_forget_can_remove_them():
    cards = {card.key: card for card in (INJURY, STRIKE_RED, ANGER)}
    room = enter_room(new_run((INJURY.key, STRIKE_RED.key), cards,
                              normal_reward_deck=(ANGER.key,), player_hp=10),
                      RoomKind.EVENT)
    started = start_event(room, LIVING_WALL)
    with pytest.raises(ValueError, match="transformable"):
        choose_event_option(started, "change", transform_card_indices=(0,))
    forgotten = choose_event_option(started, "forget", remove_card_indices=(0,))
    assert forgotten.deck == (STRIKE_RED.key,)


def test_grow_upgrades_chosen_card_and_is_disabled_without_upgrade_targets():
    result = choose_event_option(_started(), "grow", upgrade_card_indices=(1,))
    assert result.deck == (STRIKE_RED.key, DEFEND_RED.upgrade.key,
                           ASCENDERS_BANE.key)
    bane_only = start_event(enter_room(
        new_run((ASCENDERS_BANE.key,),
                {ASCENDERS_BANE.key: ASCENDERS_BANE}, player_hp=10),
        RoomKind.EVENT), LIVING_WALL)
    assert available_event_options(bane_only) == ("forget", "change")
    assert choose_event_option(bane_only, "forget").deck == (ASCENDERS_BANE.key,)
    assert choose_event_option(bane_only, "change").deck == (ASCENDERS_BANE.key,)


def test_living_wall_registry_and_option_encoding():
    assert EVENTS[LIVING_WALL.key] is LIVING_WALL
    tokens = mechanic_tokens(LIVING_WALL)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.kind == 193 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    for effect_type in (EffectType.REMOVE_MASTER_DECK_CARDS,
                        EffectType.TRANSFORM_MASTER_DECK_CARDS,
                        EffectType.UPGRADE_MASTER_DECK_CARDS):
        assert any(token.effect_type == effect_type
                   and token.resource == Resource.MASTER_DECK_CARDS
                   for token in tokens)
