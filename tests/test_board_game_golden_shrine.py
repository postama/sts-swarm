"""Golden Shrine choices from the pinned BGGoldShrine source."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import INJURY
from spire_rl.game.content.board_game.events import EVENTS, GOLDEN_SHRINE
from spire_rl.game.content.board_game.relics import ECTOPLASM, OMAMORI


def test_golden_shrine_pray_and_desecrate_are_distinct_choices():
    room = enter_room(new_run((), {}, player_hp=8, gold=1,
                              curse_deck=(INJURY.key,)), RoomKind.EVENT)
    pray = choose_event_option(start_event(room, GOLDEN_SHRINE), "pray")
    desecrate = choose_event_option(start_event(room, GOLDEN_SHRINE),
                                    "desecrate")
    assert (pray.gold, pray.deck, pray.curse_deck) == (3, (), (INJURY.key,))
    assert (desecrate.gold, desecrate.deck, desecrate.curse_deck) == (
        8, (INJURY.key,), ())
    assert pray.event_resolved and desecrate.event_resolved
    assert room.gold == 1 and room.deck == ()


def test_golden_shrine_is_registered_and_encodes_gold_curse_tradeoff():
    assert EVENTS[GOLDEN_SHRINE.key] is GOLDEN_SHRINE
    assert [option.key for option in GOLDEN_SHRINE.options] == [
        "pray", "desecrate"]
    tokens = mechanic_tokens(GOLDEN_SHRINE)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert [token.amount for token in tokens
            if token.effect_type == EffectType.GAIN_GOLD] == [
        math.log1p(2), math.log1p(7)]
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)


def test_golden_shrine_respects_existing_gold_and_curse_prevention():
    room = enter_room(new_run((), {}, player_hp=8, gold=1,
                              relics=(ECTOPLASM, OMAMORI),
                              curse_deck=(INJURY.key,)), RoomKind.EVENT)
    chosen = choose_event_option(start_event(room, GOLDEN_SHRINE),
                                 "desecrate")
    assert chosen.gold == 1
    assert chosen.deck == ()
    assert chosen.curse_deck == ()
