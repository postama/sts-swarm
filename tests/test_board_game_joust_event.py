"""The Joust resolves wagers before the die and offers Brew after failure."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, THE_JOUST
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                       GAMBLERS_BREW)
from spire_rl.game.content.board_game.relics import (ANCHOR, GAMBLING_CHIP,
                                                      TOOLBOX)


def _wager_stage(seed=0, *, gold=2, relics=(), potions=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, gold=gold,
        relics=relics, potions=potions), RoomKind.EVENT), THE_JOUST)
    assert available_event_options(started) == ("watch",)
    return choose_event_option(started, "watch")


def test_gold_wager_wins_six_gross_or_loses_two():
    won = choose_event_option(_wager_stage(0), "wager_gold")
    assert won.event_die_rolls == (6,) and won.event_die_success
    assert won.gold == 6
    assert available_event_options(won) == ("accept",)
    assert choose_event_option(won, "accept").event_resolved

    lost = choose_event_option(_wager_stage(11), "wager_gold")
    assert lost.event_die_rolls == (2,) and not lost.event_die_success
    assert lost.gold == 0
    assert choose_event_option(lost, "accept").gold == 0


def test_relic_wager_removes_relic_before_rolling():
    kept = choose_event_option(_wager_stage(
        3, relics=(ANCHOR, TOOLBOX)), "wager_relic", pay_relic_index=0)
    assert kept.relics == (TOOLBOX,)
    assert kept.event_die_rolls == (1,) and kept.event_die_success
    assert kept.gold == 8

    paid = choose_event_option(_wager_stage(
        3, relics=(TOOLBOX,)), "wager_relic", pay_relic_index=0)
    assert paid.relics == () and paid.event_die_rolls == (1,)
    assert not paid.event_die_success and paid.gold == 2


def test_potion_wager_and_brew_rescue_are_distinct_payments():
    failed = choose_event_option(_wager_stage(
        11, potions=(BLOCK_POTION, GAMBLERS_BREW)),
        "wager_potion", pay_potion_index=0)
    assert failed.potions == (GAMBLERS_BREW,)
    assert available_event_options(failed) == ("accept", "use_gamblers_brew")
    rescued = choose_event_option(failed, "use_gamblers_brew")
    assert rescued.gold == 8 and rescued.potions == () and rescued.event_resolved
    declined = choose_event_option(failed, "accept")
    assert declined.gold == 2
    assert declined.potions == (GAMBLERS_BREW,)
    assert declined.event_resolved

    spent_brew = choose_event_option(_wager_stage(
        11, potions=(GAMBLERS_BREW,)), "wager_potion", pay_potion_index=0)
    assert available_event_options(spent_brew) == ("accept",)
    with pytest.raises(ValueError, match="owned potion"):
        choose_event_option(spent_brew, "use_gamblers_brew")


def test_chip_reroll_affects_joust_and_leave_has_no_cost():
    rerolled = choose_event_option(_wager_stage(
        3, relics=(GAMBLING_CHIP,)), "wager_gold")
    assert rerolled.event_die_rolls == (1, 5)
    assert rerolled.gold == 6
    left = choose_event_option(_wager_stage(gold=0), "leave")
    assert left.gold == 0 and left.event_resolved


def test_catalog_and_encoder_preserve_three_wagers_and_conditional_payout():
    assert EVENTS[THE_JOUST.key] is THE_JOUST
    assert THE_JOUST.locks_relic_activation
    options = available_event_options(_wager_stage(gold=0))
    assert options == ("leave",)
    tokens = mechanic_tokens(THE_JOUST)
    for effect, resource in ((EffectType.LOSE_GOLD, Resource.PLAYER_GOLD),
                             (EffectType.PAY_CHOSEN_RELIC, Resource.OWNED_RELICS),
                             (EffectType.PAY_POTION, Resource.OWNED_POTIONS),
                             (EffectType.ROLL_EVENT_DIE, Resource.DIE_ROLL),
                             (EffectType.GAIN_GOLD, Resource.PLAYER_GOLD)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
    assert any(token.kind == 214 for token in tokens)
    assert any(token.kind == 217 for token in tokens)
