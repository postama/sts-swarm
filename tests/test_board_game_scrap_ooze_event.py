"""Scrap Ooze uses exact die faces, normal damage, relics, and Brew."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.events import EVENTS, SCRAP_OOZE
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                       GAMBLERS_BREW)
from spire_rl.game.content.board_game.relics import (ANCHOR, GAMBLING_CHIP,
                                                      THE_ABACUS, TOOLBOX)


def _started(seed, *, block=0, relics=(), potions=()):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, player_block=block, event_seed=seed,
        relics=relics, potions=potions,
        relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR}),
        RoomKind.EVENT), SCRAP_OOZE)


def _reached(seed, **kwargs):
    return choose_event_option(_started(seed, **kwargs), "reach")


def test_initial_leave_and_low_face_retry_pay_normal_damage():
    left = choose_event_option(_started(3), "leave_initial")
    assert left.player_hp == 10 and left.event_resolved
    blocked = _reached(3, block=1)
    assert blocked.player_hp == 10 and blocked.player_block == 0
    assert blocked.event_die_face == 1 and blocked.event_die_rolls == (1,)
    assert available_event_options(blocked) == ("reach_again", "leave")
    retried = choose_event_option(blocked, "reach_again")
    assert retried.player_hp == 9 and retried.event_die_face == 5
    assert retried.event_die_rolls == (1, 5)
    assert available_event_options(retried) == ("take_relic",)


def test_gold_and_relic_faces_resolve_distinct_rewards():
    gold = _reached(4)
    assert gold.event_die_face == 3
    taken = choose_event_option(gold, "take_gold")
    assert taken.gold == 2 and taken.player_hp == 9
    assert taken.event_resolved
    relic = choose_event_option(_reached(0), "take_relic")
    assert relic.pending_event_relic_key == ANCHOR.key
    assert claim_event_relic(relic).relics == (ANCHOR,)


def test_chip_rerolls_once_without_extra_damage():
    low = _reached(3, relics=(GAMBLING_CHIP,))
    assert "reroll_chip" in available_event_options(low)
    rerolled = choose_event_option(low, "reroll_chip")
    assert rerolled.player_hp == 9
    assert rerolled.event_die_face == 5
    assert rerolled.event_die_rolls == (1, 5)
    assert "reroll_chip" not in available_event_options(rerolled)
    with pytest.raises(ValueError, match="already used"):
        choose_event_option(rerolled, "reroll_chip")


def test_chip_can_reroll_successful_face_before_claiming_reward():
    rolled = _reached(0, relics=(GAMBLING_CHIP,))
    assert rolled.event_die_face in (5, 6)
    assert "reroll_chip" in available_event_options(rolled)
    rerolled = choose_event_option(rolled, "reroll_chip")
    assert rerolled.player_hp == rolled.player_hp == 9
    assert len(rerolled.event_die_rolls) == 2
    assert rerolled.pending_event_relic_key is None
    assert "reroll_chip" not in available_event_options(rerolled)


@pytest.mark.parametrize("seed,relic,choice,expected_face,expected_hp,expected_gold,reward", (
    (11, THE_ABACUS, "abacus_to_gold", 3, 9, 2, False),
    (1, THE_ABACUS, "abacus_to_relic", 5, 9, 0, True),
    (0, THE_ABACUS, "abacus_to_retry", 3, 8, 0, False),
    (3, TOOLBOX, "toolbox_to_relic", 6, 9, 0, True),
    (4, TOOLBOX, "toolbox_to_retry", 6, 8, 0, False),
    (6, TOOLBOX, "toolbox_to_gold", 4, 9, 2, False),
))
def test_die_relic_options_change_outcome(seed, relic, choice, expected_face,
                                          expected_hp, expected_gold, reward):
    rolled = _reached(seed, relics=(relic,))
    result = choose_event_option(rolled, choice)
    assert result.event_die_face == expected_face
    assert result.player_hp == expected_hp
    assert result.gold == expected_gold
    assert (result.pending_event_relic_key == ANCHOR.key) is reward
    assert relic.active_effects[0].type in result.used_event_die_relic_effects
    if choice.endswith("retry"):
        assert result.event_stage == "result" and not result.event_resolved
    else:
        assert result.event_resolved


def test_brew_consumes_only_brew_then_chooses_gold_or_relic():
    rolled = _reached(0, potions=(BLOCK_POTION, GAMBLERS_BREW))
    pending = choose_event_option(rolled, "use_gamblers_brew")
    assert pending.potions == (BLOCK_POTION,)
    assert available_event_options(pending) == ("brew_gold", "brew_relic")
    assert choose_event_option(pending, "brew_gold").gold == 2
    relic = choose_event_option(pending, "brew_relic")
    assert relic.pending_event_relic_key == ANCHOR.key


def test_catalog_and_encoder_expose_damage_die_and_reward_mapping():
    assert EVENTS[SCRAP_OOZE.key] is SCRAP_OOZE
    tokens = mechanic_tokens(SCRAP_OOZE)
    assert any(token.kind == 221 and token.probability == 1 / 6
               for token in tokens)
    assert any(token.kind == 222 for token in tokens)
    assert any(token.kind == 223 for token in tokens)
    for effect, resource in ((EffectType.TAKE_NORMAL_DAMAGE,
                              Resource.PLAYER_HP),
                             (EffectType.GAIN_GOLD, Resource.PLAYER_GOLD),
                             (EffectType.GAIN_RANDOM_RELIC,
                              Resource.OWNED_RELICS)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
