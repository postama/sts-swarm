"""Printed Old Coin grants ten Gold, then leaves the owned relics."""

from math import log1p

import pytest
from dataclasses import replace

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, Resource, Trigger,
                           begin_combat, equip_relic, new_run, pay_relic)
from spire_rl.game.content.board_game.relics import OLD_COIN, RELICS


def test_old_coin_grants_gold_once_and_is_not_payable():
    assert RELICS[OLD_COIN.key] is OLD_COIN
    state = new_run((), {}, player_hp=10, gold=2)
    acquired = equip_relic(state, OLD_COIN)
    assert (state.gold, acquired.gold) == (2, 12)
    assert acquired.relics == ()
    assert acquired.relic_charges == ()
    assert OLD_COIN.key not in acquired.relic_deck
    assert OLD_COIN.consumed_on_equip
    assert not OLD_COIN.usable_as_payment
    with pytest.raises(IndexError):
        pay_relic(acquired, 0)
    combat = begin_combat(acquired, EnemyDefinition("test-enemy", 5, 0))
    assert combat.player_gold == 12


def test_old_coin_model_input_includes_acquisition_and_payment_rules():
    tokens = mechanic_tokens(OLD_COIN)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == log1p(10) for token in tokens)
    assert any(token.kind == 147 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.kind == 152 and token.trigger == Trigger.EQUIP
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.kind == 274
               and token.trigger == Trigger.RELIC_OFFER_FOR_PURCHASE
               and token.resource == Resource.RELIC_REWARD_DECK for token in tokens)
    assert mechanic_tokens(replace(OLD_COIN, key="renamed coin")) == tokens


def test_separate_old_coin_copies_each_grant_gold_and_leave_no_owned_relic():
    state = new_run((), {}, player_hp=10, gold=0)
    state = equip_relic(state, OLD_COIN)
    state = equip_relic(state, OLD_COIN)
    assert state.gold == 20
    assert state.relics == ()
