"""Moai Head's relic choice gives the paid relic's price in Gold.

Source: events/BGTheMoaiHead.java.
"""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target, available_event_options,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.relics import (ANCHOR, BAG_OF_PREPARATION,
                                                      OLD_COIN)


EVENT = EventDefinition("relic exchange probe", (
    EventOptionDefinition("offer", (
        Effect(EffectType.EXCHANGE_RELIC_FOR_GOLD, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("leave"),
))


def _started(relics, *, gold=2):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, gold=gold, relics=relics), RoomKind.EVENT), EVENT)


def test_paid_relic_price_controls_gold_gain():
    started = _started((ANCHOR, BAG_OF_PREPARATION))
    assert available_event_options(started) == ("offer", "leave")
    first = choose_event_option(started, "offer", pay_relic_index=0)
    assert first.gold == 8 and first.relics == (BAG_OF_PREPARATION,)
    second = choose_event_option(started, "offer", pay_relic_index=1)
    assert second.gold == 9 and second.relics == (ANCHOR,)
    assert started.gold == 2


def test_nonpayable_and_unmapped_relics_are_not_silently_exchanged():
    unpayable = _started((OLD_COIN,))
    assert available_event_options(unpayable) == ("leave",)
    with pytest.raises(ValueError, match="payable relic"):
        choose_event_option(unpayable, "offer", pay_relic_index=0)
    unpriced = RelicDefinition("unpriced", (), usable_as_payment=True)
    with pytest.raises(NotImplementedError, match="price is unmapped"):
        choose_event_option(_started((unpriced,)), "offer", pay_relic_index=0)


def test_gold_prevention_still_applies_after_payment():
    no_gold = RelicDefinition("no gold", (), passive_effects=(
        Effect(EffectType.PREVENT_GOLD_GAIN, 0, Target.SELF),
    ), usable_as_payment=False)
    result = choose_event_option(_started((ANCHOR, no_gold)), "offer",
                                 pay_relic_index=0)
    assert result.gold == 2 and result.relics == (no_gold,)


def test_encoder_links_owned_relic_price_and_player_gold():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 205 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    effect_tokens = [token for token in tokens
                     if token.effect_type == EffectType.EXCHANGE_RELIC_FOR_GOLD]
    assert {token.resource for token in effect_tokens} == {
        Resource.OWNED_RELICS, Resource.RELIC_TRADE_VALUE, Resource.PLAYER_GOLD}
