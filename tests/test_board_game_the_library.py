"""The Library's source choices have distinct claim and healing transitions."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_card_choice,
                           choose_event_option, enter_room, new_run,
                           skip_event_card_choice, start_event)
from spire_rl.game.content.board_game.cards import (ANGER, BACKFLIP,
                                                     DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.events import EVENTS, THE_LIBRARY
from spire_rl.game.content.board_game.relics import MOLTEN_EGG, TOXIC_EGG


def _started(*, hp=5):
    rewards = (ANGER, BACKFLIP, DEFEND_RED, STRIKE_RED)
    deck = (ANGER.key, ANGER.key, BACKFLIP.key, DEFEND_RED.key,
            STRIKE_RED.key)
    return start_event(enter_room(new_run(
        (), {}, player_hp=hp, player_max_hp=10,
        normal_reward_deck=deck,
        reward_card_catalog={card.key: card for card in rewards}),
        RoomKind.EVENT), THE_LIBRARY)


def test_library_read_previews_five_draws_then_claims_one_card():
    started = _started()
    assert available_event_options(started) == ("read", "sleep")
    preview = choose_event_option(started, "read")
    assert preview.pending_event_card_options == (
        ANGER.key, BACKFLIP.key, DEFEND_RED.key, STRIKE_RED.key)
    assert preview.deck == () and preview.player_hp == 5
    claimed = claim_event_card_choice(preview, 1)
    assert claimed.deck == (BACKFLIP.key,)
    assert claimed.normal_reward_deck == (
        ANGER.key, ANGER.key, DEFEND_RED.key, STRIKE_RED.key)
    assert claimed.pending_event_card_options == ()


def test_library_sleep_heals_three_capped_by_max_hp():
    slept = choose_event_option(_started(hp=9), "sleep")
    assert slept.player_hp == 10
    assert slept.pending_event_card_options == ()


def test_library_read_can_be_skipped_after_reveal():
    shown = choose_event_option(_started(), "read")
    skipped = skip_event_card_choice(shown)
    assert skipped.deck == ()
    assert skipped.player_hp == shown.player_hp
    assert skipped.normal_reward_deck == shown.normal_reward_deck
    assert skipped.pending_event_card_options == ()
    assert skipped.pending_event_card_preview_keys == ()
    assert enter_room(skipped, RoomKind.COMBAT).current_room == RoomKind.COMBAT
    with pytest.raises(ValueError, match="no event card choice"):
        skip_event_card_choice(skipped)


def test_library_egg_previews_show_upgrades_without_spending_or_removing_copies():
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=(MOLTEN_EGG, TOXIC_EGG),
        normal_reward_deck=(ANGER.key, BACKFLIP.key),
        reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP}),
        RoomKind.EVENT), THE_LIBRARY)
    shown = choose_event_option(started, "read")
    assert shown.pending_event_card_options == (ANGER.key, BACKFLIP.key)
    assert shown.pending_event_card_preview_keys == (
        ANGER.upgrade.key, BACKFLIP.upgrade.key)
    assert shown.relic_charges == (3, 3)
    claimed = claim_event_card_choice(shown, 1)
    assert claimed.deck == (BACKFLIP.upgrade.key,)
    assert claimed.normal_reward_deck == (ANGER.key,)
    assert claimed.relic_charges == (3, 2)
    assert claimed.pending_event_card_preview_keys == ()


def test_library_registry_and_encoder_preserve_reward_and_hp_resources():
    assert EVENTS[THE_LIBRARY.key] is THE_LIBRARY
    tokens = mechanic_tokens(THE_LIBRARY)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_CHOICE
               and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP
               for token in tokens)
