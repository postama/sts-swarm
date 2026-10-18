"""The pinned mod's separate twenty-card physical boss relic deck."""

from spire_rl.game.boss_relic_deck import (BOARD_GAME_BOSS_RELIC_DECK,
                                           draw_boss_relic_key,
                                           shuffled_boss_relic_deck)
from spire_rl.game.content.board_game.relics import RELICS
from spire_rl.game import (EnemyDefinition, RoomKind, RunRegion, advance_region,
                           begin_combat, claim_boss_relic_choice, enter_room,
                           finish_combat, new_run)
from spire_rl.game.content.board_game.relics import (COFFEE_DRIPPER, EMPTY_CAGE,
                                                      SOZU, WHITE_BEAST)
import pytest


def test_source_boss_deck_has_twenty_registered_playable_relics():
    assert len(BOARD_GAME_BOSS_RELIC_DECK) == 20
    assert len(set(BOARD_GAME_BOSS_RELIC_DECK)) == 20
    assert set(BOARD_GAME_BOSS_RELIC_DECK) <= RELICS.keys()
    assert "BGEternal Feather" not in BOARD_GAME_BOSS_RELIC_DECK


def test_boss_deck_shuffle_and_draw_are_deterministic_and_rotate():
    deck = shuffled_boss_relic_deck(42)
    assert deck == shuffled_boss_relic_deck(42)
    assert set(deck) == set(BOARD_GAME_BOSS_RELIC_DECK)
    key, rotated = draw_boss_relic_key(deck)
    assert key == deck[0]
    assert rotated == deck[1:] + deck[:1]


def _finished_boss(*, region=RunRegion.EXORDIUM):
    relics = (WHITE_BEAST, SOZU, EMPTY_CAGE, COFFEE_DRIPPER)
    run = enter_room(new_run(
        (), {}, player_hp=10, region=region,
        boss_relic_deck=tuple(relic.key for relic in relics),
        relic_catalog={relic.key: relic for relic in relics}), RoomKind.BOSS)
    combat = begin_combat(run, EnemyDefinition("boss reward probe", 1, 0))
    combat.enemy_hp = 0
    return finish_combat(run, combat)


def test_won_boss_offers_three_physical_relics_then_equips_one():
    reward = _finished_boss()
    assert reward.pending_boss_relic_options == (
        WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key)
    assert reward.boss_relic_deck == (
        COFFEE_DRIPPER.key, WHITE_BEAST.key, SOZU.key, EMPTY_CAGE.key)
    with pytest.raises(ValueError, match="boss relic choice"):
        enter_room(reward, RoomKind.EVENT)
    with pytest.raises(ValueError, match="boss relic choice"):
        advance_region(reward, RunRegion.CITY)
    claimed = claim_boss_relic_choice(reward, 0)
    assert claimed.relics == (WHITE_BEAST,)
    assert claimed.pending_boss_relic_options == ()
    assert claimed.boss_relic_deck == reward.boss_relic_deck
    assert advance_region(claimed, RunRegion.CITY).region == RunRegion.CITY
    with pytest.raises(IndexError, match="boss relic option"):
        claim_boss_relic_choice(claimed, 0)


def test_ending_boss_has_no_next_region_relic_choice():
    assert _finished_boss(region=RunRegion.ENDING).pending_boss_relic_options == ()
