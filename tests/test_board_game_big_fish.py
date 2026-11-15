"""Big Fish resolves all four source branches and physical reward order."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardTag, EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.cards import (DEFEND_RED, INJURY,
                                                     PARASITE, STRIKE_RED)
from spire_rl.game.content.board_game.events import BIG_FISH, EVENTS
from spire_rl.game.content.board_game.relics import OLD_COIN, OMAMORI


def _started(*, hp=6, relic=OLD_COIN):
    cards = {card.key: card for card in
             (STRIKE_RED, STRIKE_RED.upgrade, DEFEND_RED)}
    deck = (STRIKE_RED.upgrade.key, DEFEND_RED.key, STRIKE_RED.key)
    return start_event(enter_room(new_run(
        deck, cards, player_hp=hp, player_max_hp=10,
        relic_deck=(relic.key,), relic_catalog={relic.key: relic},
        curse_deck=(INJURY.key, PARASITE.key)), RoomKind.EVENT), BIG_FISH)


def test_banana_heals_two_and_donut_upgrades_first_base_strike():
    started = _started()
    assert available_event_options(started) == (
        "banana", "donut", "box", "remove_strike")
    banana = choose_event_option(started, "banana")
    assert banana.player_hp == 8 and banana.deck == started.deck
    donut = choose_event_option(started, "donut")
    assert donut.deck == (STRIKE_RED.upgrade.key, DEFEND_RED.key,
                          STRIKE_RED.upgrade.key)
    assert started.deck[2] == STRIKE_RED.key


def test_banana_caps_at_max_hp_and_donut_without_strike_changes_nothing():
    assert choose_event_option(_started(hp=9), "banana").player_hp == 10
    cards = {DEFEND_RED.key: DEFEND_RED}
    started = start_event(enter_room(new_run(
        (DEFEND_RED.key,), cards, player_hp=10), RoomKind.EVENT), BIG_FISH)
    assert choose_event_option(started, "donut").deck == (DEFEND_RED.key,)
    assert choose_event_option(started, "remove_strike").deck == (DEFEND_RED.key,)


def test_remove_strike_prefers_base_copy_then_first_upgrade():
    removed = choose_event_option(_started(), "remove_strike")
    assert removed.deck == (STRIKE_RED.upgrade.key, DEFEND_RED.key)
    cards = {card.key: card for card in (STRIKE_RED.upgrade, DEFEND_RED)}
    upgrade_only = start_event(enter_room(new_run(
        (STRIKE_RED.upgrade.key, DEFEND_RED.key), cards, player_hp=10),
        RoomKind.EVENT), BIG_FISH)
    assert choose_event_option(upgrade_only, "remove_strike").deck == (
        DEFEND_RED.key,)


def test_box_draws_curse_before_relic_and_obtains_it_after_equip():
    revealed = choose_event_option(_started(), "box")
    assert revealed.pending_drawn_curse_key == INJURY.key
    assert revealed.pending_event_relic_key == OLD_COIN.key
    assert revealed.curse_deck == (PARASITE.key, INJURY.key)
    assert INJURY.key not in revealed.deck
    claimed = claim_event_relic(revealed)
    assert claimed.gold == 10
    assert claimed.deck[-1] == INJURY.key
    assert claimed.curse_deck == (PARASITE.key, INJURY.key)


def test_box_relic_can_prevent_the_pending_curse():
    claimed = claim_event_relic(choose_event_option(
        _started(relic=OMAMORI), "box"))
    assert claimed.relics == (OMAMORI,)
    assert INJURY.key not in claimed.deck
    assert claimed.curse_deck == (PARASITE.key, INJURY.key)


def test_big_fish_registry_and_encoder_preserve_four_distinct_choices():
    assert EVENTS[BIG_FISH.key] is BIG_FISH
    tokens = mechanic_tokens(BIG_FISH)
    assert sum(token.kind == 190 for token in tokens) == 4
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
               and token.card_tag == CardTag.STARTER_STRIKE for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_ROTATING_CURSE
               and token.resource == Resource.CURSE_REWARD_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_FIRST_TAGGED_CARD
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
