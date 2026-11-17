"""Mausoleum relic acquisition, die outcome, Curse, and Brew rescue."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.cards import INJURY
from spire_rl.game.content.board_game.events import EVENTS, THE_MAUSOLEUM
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW
from spire_rl.game.content.board_game.relics import ANCHOR, GAMBLING_CHIP, TOOLBOX


def _started(seed, *, reward=ANCHOR, potions=()):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, potions=potions,
        relic_deck=(reward.key,), relic_catalog={reward.key: reward},
        curse_deck=(INJURY.key,)), RoomKind.EVENT), THE_MAUSOLEUM)


def _rolled(seed, *, reward=ANCHOR, potions=()):
    searched = choose_event_option(_started(seed, reward=reward, potions=potions),
                                   "rummage")
    assert searched.pending_event_relic_key == reward.key
    assert available_event_options(searched) == ()
    with pytest.raises(ValueError, match="pending event reward"):
        choose_event_option(searched, "roll")
    equipped = claim_event_relic(searched)
    assert equipped.relics == (reward,)
    assert available_event_options(equipped) == ("roll",)
    return choose_event_option(equipped, "roll")


def test_leave_has_no_reward_or_curse():
    left = choose_event_option(_started(11), "leave")
    assert left.event_resolved and left.relics == () and left.deck == ()


def test_success_avoids_curse_even_when_new_relic_changes_die():
    won = _rolled(0)
    assert won.event_die_success and won.event_die_rolls == (6,)
    assert available_event_options(won) == ("claim",)
    claimed = choose_event_option(won, "claim")
    assert claimed.relics == (ANCHOR,) and claimed.deck == ()

    modified = _rolled(3, reward=TOOLBOX)
    assert modified.event_die_success and modified.event_die_rolls == (1,)
    assert choose_event_option(modified, "claim").deck == ()
    rerolled = _rolled(3, reward=GAMBLING_CHIP)
    assert rerolled.event_die_success and rerolled.event_die_rolls == (1, 5)
    assert choose_event_option(rerolled, "claim").deck == ()


def test_failure_adds_curse_unless_brew_is_spent():
    failed = _rolled(11)
    assert not failed.event_die_success and failed.event_die_rolls == (2,)
    assert available_event_options(failed) == ("claim",)
    assert choose_event_option(failed, "claim").deck == (INJURY.key,)

    with_brew = _rolled(11, potions=(GAMBLERS_BREW,))
    assert available_event_options(with_brew) == ("claim", "use_gamblers_brew")
    saved = choose_event_option(with_brew, "use_gamblers_brew")
    assert saved.relics == (ANCHOR,) and saved.deck == ()
    assert saved.potions == () and saved.event_resolved
    cursed = choose_event_option(with_brew, "claim")
    assert cursed.deck == (INJURY.key,) and cursed.potions == (GAMBLERS_BREW,)


def test_catalog_and_encoder_expose_relic_die_and_conditional_curse():
    assert EVENTS[THE_MAUSOLEUM.key] is THE_MAUSOLEUM
    tokens = mechanic_tokens(THE_MAUSOLEUM)
    for effect, resource in ((EffectType.GAIN_RANDOM_RELIC, Resource.OWNED_RELICS),
                             (EffectType.ROLL_EVENT_DIE, Resource.DIE_ROLL),
                             (EffectType.GAIN_RANDOM_CURSES, Resource.MASTER_DECK_CARDS)):
        assert any(token.effect_type == effect and token.resource == resource
                   for token in tokens)
    assert any(token.kind == 215 for token in tokens)
    assert any(token.kind == 218 for token in tokens)
