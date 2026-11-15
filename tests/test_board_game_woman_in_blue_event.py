"""Woman in Blue trades Gold for potion rewards or charges 1 HP."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, WOMAN_IN_BLUE
from spire_rl.game.content.board_game.potions import BLOCK_POTION, FIRE_POTION


def _started(*, gold=3, block=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, gold=gold, player_block=block,
        potion_deck=(BLOCK_POTION.key, FIRE_POTION.key)), RoomKind.EVENT),
        WOMAN_IN_BLUE)


def test_buy_one_and_two_offer_potions_after_payment():
    one = choose_event_option(_started(), "buy_one")
    assert one.gold == 1 and one.player_hp == 10
    assert one.pending_potion_rewards == (BLOCK_POTION,)
    two = choose_event_option(_started(), "buy_two")
    assert two.gold == 0 and two.player_hp == 10
    assert two.pending_potion_rewards == (BLOCK_POTION, FIRE_POTION)


def test_purchase_options_require_gold_and_leave_loses_hp_through_block():
    insufficient = _started(gold=1, block=2)
    assert available_event_options(insufficient) == ("leave",)
    with pytest.raises(ValueError, match="gold"):
        choose_event_option(insufficient, "buy_one")
    at_two = _started(gold=2)
    assert available_event_options(at_two) == ("buy_one", "leave")
    left = choose_event_option(insufficient, "leave")
    assert left.player_hp == 9 and left.player_block == 2
    assert left.gold == 1 and left.pending_potion_rewards == ()


def test_catalog_and_encoder_expose_gold_potion_and_hp_tradeoff():
    assert EVENTS[WOMAN_IN_BLUE.key] is WOMAN_IN_BLUE
    tokens = mechanic_tokens(WOMAN_IN_BLUE)
    assert sum(token.kind == 190 for token in tokens) == 3
    for kind, resource in ((EffectType.LOSE_GOLD, Resource.PLAYER_GOLD),
                           (EffectType.GAIN_RANDOM_POTIONS, Resource.OWNED_POTIONS),
                           (EffectType.LOSE_HP, Resource.PLAYER_HP)):
        assert any(token.effect_type == kind and token.resource == resource
                   for token in tokens)
    assert [token.amount for token in tokens
            if token.effect_type == EffectType.LOSE_GOLD] == [
                math.log1p(2), math.log1p(3)]
    assert [token.amount for token in tokens
            if token.effect_type == EffectType.GAIN_RANDOM_POTIONS] == [
                math.log1p(1), math.log1p(2)]
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.amount == math.log1p(1) for token in tokens)
