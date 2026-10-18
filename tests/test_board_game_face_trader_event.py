"""Face Trader equips the drawn relic before the payment choice."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.events import EVENTS, FACE_TRADER
from spire_rl.game.content.board_game.relics import ANCHOR, OLD_COIN, RED_MASK


def _started(reward, *, relics=()):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics,
        relic_deck=(reward.key,), relic_catalog={reward.key: reward}),
        RoomKind.EVENT), FACE_TRADER)


def test_trade_requires_payment_after_reward_equip():
    started = _started(OLD_COIN, relics=(RED_MASK,))
    assert available_event_options(started) == ("trade",)
    revealed = choose_event_option(started, "trade")
    assert revealed.pending_event_relic_key == OLD_COIN.key
    assert revealed.relics == (RED_MASK,) and revealed.gold == 0
    with pytest.raises(ValueError, match="requires a relic choice"):
        claim_event_relic(revealed)
    claimed = claim_event_relic(revealed, pay_relic_index=0)
    assert claimed.relics == (OLD_COIN,)
    assert claimed.gold == 10
    assert claimed.pending_event_relic_key is None


def test_new_reward_can_be_paid_or_old_coin_kept_when_none_payable():
    paid = claim_event_relic(choose_event_option(_started(ANCHOR), "trade"),
                             pay_relic_index=0)
    assert paid.relics == ()
    coin = claim_event_relic(choose_event_option(_started(OLD_COIN), "trade"))
    assert coin.relics == (OLD_COIN,) and coin.gold == 10


def test_catalog_and_encoder_only_expose_reachable_trade():
    assert EVENTS[FACE_TRADER.key] is FACE_TRADER
    assert FACE_TRADER.locks_relic_activation
    assert tuple(option.key for option in FACE_TRADER.options) == ("trade",)
    tokens = mechanic_tokens(FACE_TRADER)
    assert sum(token.kind == 190 for token in tokens) == 1
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.effect_type == EffectType.PAY_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
