"""Prismatic three-card Event rare offers use distinct physical rare decks."""

import pytest

from spire_rl.game import (BoardGameClass, CardRewardSource, DailyModifier,
                           RoomKind, RunMode, claim_rare_card_choice,
                           choose_event_option, enter_room, equip_relic,
                           finish_neow_daily_blessing, new_run,
                           skip_rare_card_choice, start_event,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import (ADRENALINE, BACKFLIP,
                                                     FEED, SEEK, ZAP)
from spire_rl.game.content.board_game.events import CURSED_TOME
from spire_rl.game.content.board_game.relics import ENCHIRIDION


SOURCES = (BoardGameClass.IRONCLAD, BoardGameClass.SILENT,
           BoardGameClass.DEFECT)


def _tome():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.PRISMATIC_SHARD}),
                  rare_reward_deck=(FEED.key,), curse_deck=("BGInjury",),
                  other_normal_reward_decks={
                      BoardGameClass.SILENT: (BACKFLIP.key,),
                      BoardGameClass.DEFECT: (ZAP.key,)},
                  other_rare_reward_decks={
                      BoardGameClass.SILENT: (ADRENALINE.key,),
                      BoardGameClass.DEFECT: (SEEK.key,)})
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    return start_event(enter_room(run, RoomKind.EVENT), CURSED_TOME)


def test_cursed_tome_rare_offer_uses_chosen_decks_and_claimed_source():
    shown = choose_event_option(_tome(), "curse_and_rare_offer",
                                rare_reward_sources=SOURCES)
    assert shown.deck == ("BGInjury",)
    assert shown.pending_rare_card_options == (
        FEED.key, ADRENALINE.key, SEEK.key)
    assert shown.pending_rare_card_sources == tuple(
        CardRewardSource(source, rare=True) for source in SOURCES)
    claimed = claim_rare_card_choice(shown, 2)
    assert claimed.deck == ("BGInjury", SEEK.key)
    assert claimed.other_rare_reward_decks[BoardGameClass.DEFECT] == ()
    assert claimed.rare_reward_deck == (FEED.key,)
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == (
        ADRENALINE.key,)
    assert claimed.pending_rare_card_sources == ()


def test_skipping_tome_rare_offer_retains_all_physical_copies():
    shown = choose_event_option(_tome(), "curse_and_rare_offer",
                                rare_reward_sources=SOURCES)
    skipped = skip_rare_card_choice(shown)
    assert skipped.deck == ("BGInjury",)
    assert skipped.pending_rare_card_sources == ()
    assert skipped.rare_reward_deck == (FEED.key,)
    assert skipped.other_rare_reward_decks[BoardGameClass.SILENT] == (
        ADRENALINE.key,)


def test_event_rare_offer_rejects_missing_or_wrong_deck_selection():
    state = _tome()
    with pytest.raises(ValueError, match="three distinct rare"):
        choose_event_option(state, "curse_and_rare_offer")
    with pytest.raises(ValueError, match="three distinct rare"):
        choose_event_option(state, "curse_and_rare_offer",
                            rare_reward_sources=(BoardGameClass.IRONCLAD,) * 3)
    with pytest.raises(ValueError, match="does not offer a rare card choice"):
        choose_event_option(state, "normal_pack", rare_reward_sources=SOURCES)


def test_enchiridion_five_card_interaction_is_explicitly_unresolved():
    state = _tome()
    with pytest.raises(NotImplementedError, match="non-three-card rare offer"):
        equip_relic(state, ENCHIRIDION)
