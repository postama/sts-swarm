"""World of Goop source choices combine Block, Gold, relics, and Curses."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.cards import INJURY
from spire_rl.game.content.board_game.events import EVENTS, WORLD_OF_GOOP
from spire_rl.game.content.board_game.relics import OLD_COIN, OMAMORI


def _started(*, gold=0, block=1):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, gold=gold, player_block=block,
        relic_deck=(OLD_COIN.key,), relic_catalog={OLD_COIN.key: OLD_COIN},
        curse_deck=(INJURY.key,)), RoomKind.EVENT), WORLD_OF_GOOP)


def test_gather_gold_takes_normal_damage_before_gaining_three_gold():
    started = _started()
    assert available_event_options(started) == (
        "gather_gold", "gain_relic", "leave")
    result = choose_event_option(started, "gather_gold")
    assert (result.player_block, result.player_hp, result.gold) == (0, 9, 3)


def test_gain_relic_resolves_equip_before_curse():
    revealed = choose_event_option(_started(), "gain_relic")
    assert revealed.pending_event_relic_key == OLD_COIN.key
    assert revealed.relics == () and revealed.deck == ()
    claimed = claim_event_relic(revealed)
    assert claimed.relics == (OLD_COIN,)
    assert claimed.gold == 10
    assert claimed.deck == (INJURY.key,)
    assert claimed.curse_deck == ()


def test_drawn_omamori_prevents_the_followup_curse():
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, relic_deck=(OMAMORI.key,),
        relic_catalog={OMAMORI.key: OMAMORI}, curse_deck=(INJURY.key,)),
        RoomKind.EVENT), WORLD_OF_GOOP)
    claimed = claim_event_relic(choose_event_option(started, "gain_relic"))
    assert claimed.relics == (OMAMORI,)
    assert claimed.deck == ()
    assert claimed.curse_deck == ()


def test_leave_loses_at_most_one_gold_even_at_zero():
    assert choose_event_option(_started(gold=0), "leave").gold == 0
    assert choose_event_option(_started(gold=4), "leave").gold == 3


def test_world_of_goop_registry_and_typed_effect_order():
    assert EVENTS[WORLD_OF_GOOP.key] is WORLD_OF_GOOP
    tokens = mechanic_tokens(WORLD_OF_GOOP)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert [token.effect_type for token in tokens if token.kind == 5
            and token.resource != Resource.PLAYER_BLOCK] == [
                EffectType.TAKE_NORMAL_DAMAGE, EffectType.GAIN_GOLD,
                EffectType.GAIN_RANDOM_RELIC, EffectType.GAIN_RANDOM_CURSES,
                EffectType.LOSE_GOLD_UP_TO]
    assert any(token.effect_type == EffectType.TAKE_NORMAL_DAMAGE
               and token.resource == Resource.PLAYER_BLOCK
               for token in tokens)
