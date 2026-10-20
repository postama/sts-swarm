"""The pinned mod's separate twenty-card physical boss relic deck."""

from spire_rl.game.boss_relic_deck import (BOARD_GAME_BOSS_RELIC_DECK,
                                           draw_boss_relic_key,
                                           shuffled_boss_relic_deck)
from spire_rl.game.content.board_game.relics import RELICS
from spire_rl.game import (EnemyDefinition, RoomKind, RunRegion, advance_region,
                           begin_combat, claim_boss_card_choice, claim_boss_relic_choice,
                           claim_rare_card_choice,
                           claim_relic_reward, enter_room,
                           finish_combat, new_run, skip_boss_card_choice,
                           skip_boss_relic_choice)
from spire_rl.game.content.board_game.relics import (COFFEE_DRIPPER, EMPTY_CAGE,
                                                      ENCHIRIDION, CALLING_BELL,
                                                      ANCHOR, BLOOD_VIAL,
                                                      BLUE_CANDLE, SOZU, WHITE_BEAST)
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


def _finished_boss(*, region=RunRegion.EXORDIUM, rare_reward_deck=(),
                   relics=(WHITE_BEAST, SOZU, EMPTY_CAGE, COFFEE_DRIPPER)):
    run = enter_room(new_run(
        (), {}, player_hp=10, region=region,
        boss_relic_deck=tuple(relic.key for relic in relics),
        rare_reward_deck=rare_reward_deck,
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
    assert claimed.boss_relic_deck == (COFFEE_DRIPPER.key, SOZU.key,
                                      EMPTY_CAGE.key)
    assert advance_region(claimed, RunRegion.CITY).region == RunRegion.CITY
    with pytest.raises(IndexError, match="boss relic option"):
        claim_boss_relic_choice(claimed, 0)


def test_won_boss_relics_can_be_skipped_without_losing_rare_card_choice():
    reward = _finished_boss(rare_reward_deck=(
        "BGFeed", "BGImpervious", "BGOffering", "BGExhume"))
    skipped = skip_boss_relic_choice(reward)
    assert skipped.relics == ()
    assert skipped.pending_boss_relic_options == ()
    assert skipped.boss_relic_deck == reward.boss_relic_deck
    assert skipped.pending_boss_card_options == reward.pending_boss_card_options
    claimed_card = claim_boss_card_choice(skipped, 0)
    assert claimed_card.deck == ("BGFeed",)
    assert advance_region(claimed_card, RunRegion.CITY).region == RunRegion.CITY
    with pytest.raises(ValueError, match="no boss relic choice"):
        skip_boss_relic_choice(skipped)


@pytest.mark.parametrize("region", (RunRegion.BEYOND, RunRegion.ENDING))
def test_later_boss_has_no_next_act_chest_choice(region):
    reward = _finished_boss(region=region, rare_reward_deck=(
        "BGFeed", "BGImpervious", "BGOffering"))
    assert reward.pending_boss_relic_options == ()
    assert reward.pending_boss_card_options == ()


def test_boss_rare_card_and_relic_can_be_claimed_in_either_order():
    reward = _finished_boss(rare_reward_deck=(
        "BGFeed", "BGImpervious", "BGOffering", "BGExhume"))
    assert reward.pending_boss_card_options == (
        "BGFeed", "BGImpervious", "BGOffering")
    assert reward.rare_reward_deck == (
        "BGExhume", "BGFeed", "BGImpervious", "BGOffering")
    relic_first = claim_boss_card_choice(claim_boss_relic_choice(reward, 0), 0)
    card_first = claim_boss_relic_choice(claim_boss_card_choice(reward, 0), 0)
    for claimed in (relic_first, card_first):
        assert claimed.relics == (WHITE_BEAST,)
        assert claimed.deck == ("BGFeed",)
        assert claimed.pending_boss_relic_options == ()
        assert claimed.pending_boss_card_options == ()
        assert claimed.rare_reward_deck == (
            "BGExhume", "BGImpervious", "BGOffering")


def test_boss_rare_card_can_be_skipped_without_losing_relic_choice():
    reward = _finished_boss(rare_reward_deck=(
        "BGFeed", "BGImpervious", "BGOffering", "BGExhume"))
    skipped = skip_boss_card_choice(reward)
    assert skipped.deck == ()
    assert skipped.pending_boss_card_options == ()
    assert skipped.pending_boss_card_preview_keys == ()
    assert skipped.rare_reward_deck == reward.rare_reward_deck
    assert skipped.pending_boss_relic_options == reward.pending_boss_relic_options
    claimed_relic = claim_boss_relic_choice(skipped, 0)
    assert claimed_relic.relics == (WHITE_BEAST,)
    assert advance_region(claimed_relic, RunRegion.CITY).region == RunRegion.CITY
    with pytest.raises(ValueError, match="no boss card choice"):
        skip_boss_card_choice(skipped)


def test_enchiridion_choice_and_boss_card_choice_remain_independent():
    rare_cards = ("BGExhume", "BGBerserk", "BGDouble Tap", "BGUppercut",
                  "BGFiend Fire", "BGBludgeon", "BGImmolate", "BGBarricade")
    reward = _finished_boss(
        rare_reward_deck=rare_cards,
        relics=(ENCHIRIDION, WHITE_BEAST, SOZU, COFFEE_DRIPPER))
    assert reward.pending_boss_card_options == rare_cards[:3]
    relic_first = claim_boss_relic_choice(reward, 0)
    assert relic_first.pending_boss_card_options == rare_cards[:3]
    assert relic_first.pending_rare_card_options == rare_cards[3:]
    with pytest.raises(ValueError, match="relic rare card choice"):
        claim_boss_card_choice(relic_first, 0)
    relic_first = claim_boss_card_choice(
        claim_rare_card_choice(relic_first, 0), 0)
    card_first = claim_rare_card_choice(
        claim_boss_relic_choice(claim_boss_card_choice(reward, 0), 0), 0)
    assert relic_first.deck == ("BGUppercut", "BGExhume")
    assert card_first.deck == ("BGExhume", "BGUppercut")
    for claimed in (relic_first, card_first):
        assert claimed.pending_rare_card_options == ()
        assert claimed.pending_boss_card_options == ()
        assert claimed.pending_boss_relic_options == ()
        assert ENCHIRIDION not in claimed.relics


def test_calling_bell_rewards_and_curse_resolve_before_boss_card():
    run = enter_room(new_run(
        (), {}, player_hp=10,
        boss_relic_deck=(CALLING_BELL.key, SOZU.key, WHITE_BEAST.key),
        relic_deck=(ANCHOR.key, BLOOD_VIAL.key, BLUE_CANDLE.key),
        rare_reward_deck=("BGFeed", "BGImpervious", "BGOffering")),
        RoomKind.BOSS)
    combat = begin_combat(run, EnemyDefinition("boss bell probe", 1, 0))
    combat.enemy_hp = 0
    reward = finish_combat(run, combat)
    bell = claim_boss_relic_choice(reward, 0)
    assert bell.pending_relic_rewards == (
        ANCHOR.key, BLOOD_VIAL.key, BLUE_CANDLE.key)
    with pytest.raises(ValueError, match="pending reward"):
        claim_boss_card_choice(bell, 0)
    for _ in range(3):
        bell = claim_relic_reward(bell, 0)
    assert len(bell.deck) == 1
    claimed = claim_boss_card_choice(bell, 0)
    assert "BGFeed" in claimed.deck
    assert claimed.pending_boss_card_options == ()
