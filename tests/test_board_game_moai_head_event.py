"""The Moai Head uses source relic prices and heal-then-normal-damage order."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, THE_MOAI_HEAD
from spire_rl.game.content.board_game.relics import (ANCHOR, ECTOPLASM,
                                                      OLD_COIN, RED_MASK)


def _started(*, hp=5, block=0, relics=(), gold=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=hp, player_max_hp=10, player_block=block,
        relics=relics, gold=gold), RoomKind.EVENT), THE_MOAI_HEAD)


def test_relic_offer_uses_selected_source_price_not_displayed_333():
    started = _started(relics=(ANCHOR, RED_MASK), gold=1)
    assert available_event_options(started) == ("offer_relic", "heal")
    anchor = choose_event_option(started, "offer_relic", pay_relic_index=0)
    assert anchor.gold == 7 and anchor.relics == (RED_MASK,)
    mask = choose_event_option(started, "offer_relic", pay_relic_index=1)
    assert mask.gold == 8 and mask.relics == (ANCHOR,)


def test_trade_requires_payable_relic_and_respects_gold_prevention():
    no_payment = _started(relics=(OLD_COIN,))
    assert available_event_options(no_payment) == ("heal",)
    with pytest.raises(ValueError, match="payable relic"):
        choose_event_option(no_payment, "offer_relic", pay_relic_index=0)
    prevented = choose_event_option(_started(relics=(ANCHOR, ECTOPLASM), gold=2),
                                    "offer_relic", pay_relic_index=0)
    assert prevented.gold == 2 and prevented.relics == (ECTOPLASM,)


def test_heal_resolves_before_two_normal_damage_and_block_absorbs_it():
    unblocked = choose_event_option(_started(hp=5), "heal")
    assert (unblocked.player_hp, unblocked.player_block) == (8, 0)
    blocked = choose_event_option(_started(hp=5, block=1), "heal")
    assert (blocked.player_hp, blocked.player_block) == (9, 0)
    fully_blocked = choose_event_option(_started(hp=5, block=2), "heal")
    assert (fully_blocked.player_hp, fully_blocked.player_block) == (10, 0)


def test_catalog_and_encoder_expose_trade_price_hp_and_block():
    assert EVENTS[THE_MOAI_HEAD.key] is THE_MOAI_HEAD
    assert THE_MOAI_HEAD.locks_relic_activation
    tokens = mechanic_tokens(THE_MOAI_HEAD)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert any(token.effect_type == EffectType.EXCHANGE_RELIC_FOR_GOLD
               and token.resource == Resource.RELIC_TRADE_VALUE for token in tokens)
    assert any(token.effect_type == EffectType.HEAL_TO_MAX_HP
               and token.resource == Resource.PLAYER_MAX_HP for token in tokens)
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_BLOCK for token in tokens)
