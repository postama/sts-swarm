"""Ssserpent Head pays two Gold for Event rooms before The Ending."""

from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, RunRegion, Trigger,
                           enter_room, new_run, pay_relic)
from spire_rl.game.content.board_game.relics import RELICS, SSSERPENT_HEAD


def test_ssserpent_head_event_room_gold_and_ending_exclusion():
    assert RELICS[SSSERPENT_HEAD.key] is SSSERPENT_HEAD
    state = new_run((), {}, player_hp=10, gold=1,
                    relics=(SSSERPENT_HEAD,))
    assert enter_room(state, RoomKind.COMBAT).gold == 1
    assert enter_room(state, RoomKind.SHOP).gold == 1
    first = enter_room(state, RoomKind.EVENT)
    second = enter_room(first, RoomKind.EVENT)
    assert (first.gold, second.gold) == (3, 5)
    ending = new_run((), {}, player_hp=10, gold=1,
                     relics=(SSSERPENT_HEAD,), region=RunRegion.ENDING)
    assert enter_room(ending, RoomKind.EVENT).gold == 1


def test_ssserpent_head_encodes_trigger_condition_and_gold_amount():
    tokens = mechanic_tokens(SSSERPENT_HEAD)
    assert any(token.trigger == Trigger.EVENT_ROOM_ENTERED for token in tokens)
    assert any(token.kind == 149 and token.resource == Resource.RUN_REGION
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.amount == log1p(2)
               and token.resource == Resource.PLAYER_GOLD for token in tokens)


def test_ssserpent_head_stops_paying_after_it_is_given_away():
    state = new_run((), {}, player_hp=10, gold=1,
                    relics=(SSSERPENT_HEAD,))
    first = enter_room(state, RoomKind.EVENT)
    spent = pay_relic(first, 0)
    second = enter_room(spent, RoomKind.EVENT)
    assert (first.gold, second.gold) == (3, 3)
