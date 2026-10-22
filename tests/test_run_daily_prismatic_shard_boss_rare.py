"""Rulebook v2.30 p21: Prismatic rare rewards use distinct character decks."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, CardRewardSource, DailyModifier,
                           EnemyDefinition, Resource, RoomKind, RunMode,
                           begin_combat, claim_boss_card_choice, enter_room,
                           finish_combat, finish_neow_daily_blessing, new_run,
                           skip_boss_card_choice, skip_boss_relic_choice,
                           start_neow_daily_blessing)
from spire_rl.game.content.board_game.cards import (ADRENALINE, BACKFLIP,
                                                     BLADE_DANCE, FEED, SEEK,
                                                     ZAP)
from spire_rl.game.content.board_game.relics import (EMPTY_CAGE, SOZU,
                                                      WHITE_BEAST)


SOURCES = (BoardGameClass.IRONCLAD, BoardGameClass.SILENT,
           BoardGameClass.DEFECT)


def _won_boss():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.PRISMATIC_SHARD}),
                  rare_reward_deck=(FEED.key,),
                  other_normal_reward_decks={
                      BoardGameClass.SILENT: (BACKFLIP.key,),
                      BoardGameClass.DEFECT: (ZAP.key,)},
                  other_rare_reward_decks={
                      BoardGameClass.SILENT: (ADRENALINE.key, BLADE_DANCE.key),
                      BoardGameClass.DEFECT: (SEEK.key,)},
                  boss_relic_deck=(WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key))
    run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    run = enter_room(run, RoomKind.BOSS)
    combat = begin_combat(run, EnemyDefinition("boss reward probe", 1, 0))
    combat.enemy_hp = 0
    return run, combat


def test_boss_rare_preview_tracks_each_physical_character_deck():
    run, combat = _won_boss()
    offered = finish_combat(run, combat, boss_rare_sources=SOURCES)
    assert offered.pending_boss_card_options == (
        FEED.key, ADRENALINE.key, SEEK.key)
    assert offered.pending_boss_card_sources == tuple(
        CardRewardSource(source, rare=True) for source in SOURCES)
    assert offered.other_rare_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key, ADRENALINE.key)
    assert offered.pending_boss_relic_options == (
        WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key)
    claimed = claim_boss_card_choice(skip_boss_relic_choice(offered), 1)
    assert claimed.deck == (ADRENALINE.key,)
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key,)
    assert claimed.rare_reward_deck == (FEED.key,)
    assert claimed.other_rare_reward_decks[BoardGameClass.DEFECT] == (SEEK.key,)
    assert claimed.pending_boss_card_sources == ()
    origin = mechanic_tokens(offered.pending_boss_card_sources[1])[1]
    assert origin.resource == Resource.RARE_REWARD_CARDS
    assert origin.reward_character == BoardGameClass.SILENT


def test_skipping_boss_rare_choice_preserves_all_source_copies():
    run, combat = _won_boss()
    offered = finish_combat(run, combat, boss_rare_sources=SOURCES)
    skipped = skip_boss_card_choice(offered)
    assert skipped.pending_boss_card_options == ()
    assert skipped.pending_boss_card_sources == ()
    assert skipped.rare_reward_deck == (FEED.key,)
    assert skipped.other_rare_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key, ADRENALINE.key)


def test_claiming_own_boss_rare_card_removes_only_own_copy():
    run, combat = _won_boss()
    offered = finish_combat(run, combat, boss_rare_sources=SOURCES)
    claimed = claim_boss_card_choice(skip_boss_relic_choice(offered), 0)
    assert claimed.deck == (FEED.key,)
    assert claimed.rare_reward_deck == ()
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key, ADRENALINE.key)


def test_boss_rare_sources_are_required_and_must_be_distinct_characters():
    run, combat = _won_boss()
    with pytest.raises(ValueError, match="three distinct rare"):
        finish_combat(run, combat)
    with pytest.raises(ValueError, match="three distinct rare"):
        finish_combat(run, combat, boss_rare_sources=(
            BoardGameClass.IRONCLAD,) * 3)
    with pytest.raises(ValueError, match="unavailable"):
        finish_combat(run, combat, boss_rare_sources=(
            BoardGameClass.IRONCLAD, BoardGameClass.SILENT,
            BoardGameClass.WATCHER))
    assert run.rare_reward_deck == (FEED.key,)
