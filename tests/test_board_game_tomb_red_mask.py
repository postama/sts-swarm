"""Tomb of Lord Red Mask gates the mask and pays all Gold for a relic."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.events import EVENTS, TOMB_RED_MASK
from spire_rl.game.content.board_game.relics import ECTOPLASM, OLD_COIN, RED_MASK


def _started(*, gold=4, relics=()):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, gold=gold, relics=relics,
        relic_deck=(OLD_COIN.key,), relic_catalog={OLD_COIN.key: OLD_COIN}),
        RoomKind.EVENT), TOMB_RED_MASK)


def test_wear_mask_requires_red_mask_and_gains_six_gold():
    missing = _started()
    assert available_event_options(missing) == ("pay", "leave")
    with pytest.raises(ValueError, match="owned relic"):
        choose_event_option(missing, "wear_mask")
    owned = _started(relics=(RED_MASK,))
    assert available_event_options(owned) == ("pay", "wear_mask", "leave")
    worn = choose_event_option(owned, "wear_mask")
    assert worn.gold == 10 and worn.relics == (RED_MASK,)
    blocked = choose_event_option(_started(relics=(RED_MASK, ECTOPLASM)),
                                  "wear_mask")
    assert blocked.gold == 4


def test_pay_spends_all_gold_before_equip_trigger():
    revealed = choose_event_option(_started(gold=4), "pay")
    assert revealed.gold == 0
    assert revealed.pending_event_relic_key == OLD_COIN.key
    claimed = claim_event_relic(revealed)
    assert claimed.gold == 10
    assert claimed.relics == ()
    assert claim_event_relic(choose_event_option(_started(gold=0),
                                                "pay")).gold == 10


def test_leave_preserves_gold_and_event_encodes_gate_and_payment():
    left = choose_event_option(_started(), "leave")
    assert left.gold == 4 and left.relics == ()
    assert EVENTS[TOMB_RED_MASK.key] is TOMB_RED_MASK
    tokens = mechanic_tokens(TOMB_RED_MASK)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.kind == 196 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_ALL_GOLD
               and token.resource == Resource.PLAYER_GOLD
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC
               and token.resource == Resource.OWNED_RELICS
               for token in tokens)
