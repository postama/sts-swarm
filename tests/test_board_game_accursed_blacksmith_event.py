"""Accursed Blacksmith's reachable forge and rummage paths."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.cards import INJURY, STRIKE_RED
from spire_rl.game.content.board_game.events import ACCURSED_BLACKSMITH, EVENTS
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW
from spire_rl.game.content.board_game.relics import ANCHOR, GAMBLING_CHIP, TOOLBOX


def _started(seed=0, *, deck=(STRIKE_RED.key,), reward=ANCHOR, potions=(), block=0):
    return start_event(enter_room(new_run(
        deck, {STRIKE_RED.key: STRIKE_RED}, player_hp=10,
        player_block=block, event_seed=seed, potions=potions,
        relic_deck=(reward.key,), relic_catalog={reward.key: reward},
        curse_deck=(INJURY.key,)), RoomKind.EVENT), ACCURSED_BLACKSMITH)


def _rolled(seed, *, reward=ANCHOR, potions=()):
    searched = choose_event_option(_started(seed, reward=reward, potions=potions),
                                   "rummage")
    equipped = claim_event_relic(searched)
    return choose_event_option(equipped, "roll")


def test_forge_loses_hp_through_block_and_upgrades_selected_card():
    started = _started(block=3)
    assert available_event_options(started) == ("forge", "rummage")
    forged = choose_event_option(started, "forge", upgrade_card_indices=(0,))
    assert forged.player_hp == 8 and forged.player_block == 3
    assert forged.deck == (STRIKE_RED.upgrade.key,) and forged.event_resolved
    no_cards = _started(deck=())
    assert available_event_options(no_cards) == ("rummage",)


def test_rummage_rolls_after_relic_equip_and_curses_on_failure():
    won = _rolled(3, reward=TOOLBOX)
    assert won.event_die_success and won.event_die_rolls == (1,)
    assert choose_event_option(won, "claim").deck == (STRIKE_RED.key,)

    failed = _rolled(11)
    assert not failed.event_die_success and failed.event_die_rolls == (2,)
    assert available_event_options(failed) == ("claim",)
    assert choose_event_option(failed, "claim").deck == (
        STRIKE_RED.key, INJURY.key)


def test_brew_can_avoid_failed_roll_curse():
    failed = _rolled(11, potions=(GAMBLERS_BREW,))
    assert available_event_options(failed) == ("claim", "use_gamblers_brew")
    saved = choose_event_option(failed, "use_gamblers_brew")
    assert saved.deck == (STRIKE_RED.key,) and saved.potions == ()
    assert saved.relics == (ANCHOR,) and saved.event_resolved


def test_newly_rummaged_gambling_chip_rerolls_before_curse_result():
    won = _rolled(3, reward=GAMBLING_CHIP)
    assert won.relics == (GAMBLING_CHIP,)
    assert won.event_die_rolls == (1, 5)
    assert won.event_die_success
    assert choose_event_option(won, "claim").deck == (STRIKE_RED.key,)

    lost = _rolled(11, reward=GAMBLING_CHIP)
    assert lost.event_die_rolls == (2, 2)
    assert not lost.event_die_success
    assert choose_event_option(lost, "claim").deck == (
        STRIKE_RED.key, INJURY.key)


def test_catalog_and_encoder_expose_forge_and_die_tradeoff():
    assert EVENTS[ACCURSED_BLACKSMITH.key] is ACCURSED_BLACKSMITH
    assert all(option.key != "leave" for option in ACCURSED_BLACKSMITH.options)
    tokens = mechanic_tokens(ACCURSED_BLACKSMITH)
    for effect, resource in ((EffectType.UPGRADE_MASTER_DECK_CARDS,
                              Resource.MASTER_DECK_CARDS),
                             (EffectType.GAIN_RANDOM_RELIC, Resource.OWNED_RELICS),
                             (EffectType.ROLL_EVENT_DIE, Resource.DIE_ROLL),
                             (EffectType.GAIN_RANDOM_CURSES,
                              Resource.MASTER_DECK_CARDS)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
    assert any(token.kind == 217 for token in tokens)
    assert any(token.kind == 218 for token in tokens)
