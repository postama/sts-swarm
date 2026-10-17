"""Rotating colorless previews and per-pack choices for source event rewards."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           claim_colorless_card_choice, choose_event_option,
                           enter_room, new_run, open_colorless_card_pack,
                           skip_colorless_card_pack, start_event)
from spire_rl.game.content.board_game.cards import BLIND, FINESSE, TRIP


EVENT = EventDefinition("colorless reward probe", (EventOptionDefinition(
    "remember", (Effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 2, Target.SELF),)),))


def _offered():
    return choose_event_option(start_event(enter_room(new_run(
        (), {}, player_hp=10,
        colorless_reward_deck=(BLIND.key, FINESSE.key, TRIP.key),
        reward_card_catalog={card.key: card for card in (BLIND, FINESSE, TRIP)}),
        RoomKind.EVENT), EVENT), "remember")


def test_two_packs_claim_one_card_each_and_remove_physical_copies():
    offered = _offered()
    assert offered.pending_colorless_card_packs == 2
    first = open_colorless_card_pack(offered)
    assert first.pending_colorless_card_options == (BLIND.key, FINESSE.key, TRIP.key)
    assert first.colorless_reward_deck == (BLIND.key, FINESSE.key, TRIP.key)
    with pytest.raises(ValueError, match="no unopened"):
        open_colorless_card_pack(first)
    claimed = claim_colorless_card_choice(first, 1)
    assert claimed.deck == (FINESSE.key,)
    assert claimed.colorless_reward_deck == (BLIND.key, TRIP.key)
    assert claimed.pending_colorless_card_packs == 1
    second = open_colorless_card_pack(claimed)
    assert second.pending_colorless_card_options == (BLIND.key, TRIP.key, BLIND.key)
    finished = claim_colorless_card_choice(second, 1)
    assert finished.deck == (FINESSE.key, TRIP.key)
    assert finished.colorless_reward_deck == (BLIND.key,)
    assert finished.pending_colorless_card_packs == 0


def test_skip_preserves_deck_and_pending_pack_blocks_room_transition():
    offered = _offered()
    with pytest.raises(ValueError, match="colorless card packs"):
        enter_room(offered, RoomKind.COMBAT)
    first = open_colorless_card_pack(offered)
    skipped = skip_colorless_card_pack(first)
    assert skipped.colorless_reward_deck == first.colorless_reward_deck
    assert skipped.pending_colorless_card_packs == 1
    assert skipped.pending_colorless_card_options == ()
    with pytest.raises(IndexError, match="option index"):
        claim_colorless_card_choice(skipped, 0)


def test_colorless_effect_encodes_distinct_reward_resource():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.OFFER_COLORLESS_CARD_PACKS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               for token in tokens)
    with pytest.raises(ValueError, match="positive pack count"):
        Effect(EffectType.OFFER_COLORLESS_CARD_PACKS, 0, Target.SELF)
