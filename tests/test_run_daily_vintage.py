"""Rulebook v2.30 p21: Vintage replaces Encounter Card Rewards with relics."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, RunMode, UsePotion,
                           begin_combat, claim_gold_reward, claim_relic_reward, enter_room,
                           equip_relic, finish_combat,
                           finish_neow_daily_blessing, new_run,
                           skip_relic_reward, start_neow_daily_blessing, step)
from spire_rl.game.content.board_game.cards import CARDS, CLEAVE, STRIKE_RED
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.content.board_game.relics import ANCHOR, ORRERY
from spire_rl.game.daily_modifiers import VINTAGE


def _daily_run(modifiers=(DailyModifier.VINTAGE,)):
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=5,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset(modifiers),
                  normal_reward_deck=(CLEAVE.key,),
                  relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR,
                                                            ORRERY.key: ORRERY},
                  potions=(FIRE_POTION,))
    return finish_neow_daily_blessing(start_neow_daily_blessing(run))


def _win_room(run, room):
    entered = enter_room(run, room)
    won = step(begin_combat(entered, EnemyDefinition("vintage foe", 1, 0)),
               UsePotion(0))
    assert won.winner == "player"
    return finish_combat(entered, won,
                         encounter_reward=EncounterRewardDefinition(
                             "vintage foe", gold=2))


def test_vintage_encounter_replaces_card_pack_with_physical_relic_reward():
    offered = _win_room(_daily_run(), RoomKind.COMBAT)
    assert offered.pending_normal_card_packs == 0
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    assert offered.pending_relic_reward_source == "daily:vintage:encounter"
    assert offered.pending_gold_rewards == (2,)
    assert offered.normal_reward_deck == (CLEAVE.key,)
    claimed = claim_relic_reward(claim_gold_reward(offered), 0)
    assert claimed.relics == (ANCHOR,)
    assert claimed.relic_deck == ()
    assert claimed.pending_relic_rewards == ()
    skipped = skip_relic_reward(claim_gold_reward(offered), 0)
    assert skipped.relics == ()
    assert skipped.relic_deck == (ANCHOR.key,)


def test_vintage_does_not_replace_elite_or_relic_granted_card_rewards():
    elite = _win_room(_daily_run(), RoomKind.ELITE)
    assert elite.pending_normal_card_packs == 1
    assert elite.pending_relic_rewards == ()
    from_relic = equip_relic(_daily_run(), ORRERY)
    assert from_relic.pending_normal_card_packs == 4
    assert from_relic.pending_relic_rewards == ()


def test_vintage_and_transformed_conflict_is_explicit_for_custom_runs():
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=5,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.VINTAGE,
                                             DailyModifier.TRANSFORMED}))
    with pytest.raises(NotImplementedError, match="conflict"):
        start_neow_daily_blessing(run)


def test_vintage_encodes_encounter_only_replacement_and_relic_pool():
    tokens = mechanic_tokens(VINTAGE)
    replaced = next(token for token in tokens if token.kind == 289)
    gained = next(token for token in tokens
                  if token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
                  and token.resource == Resource.OWNED_RELICS)
    assert replaced.room_kind == RoomKind.COMBAT
    assert replaced.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
    assert replaced.resource == Resource.NORMAL_REWARD_CARDS
    assert tokens.index(replaced) < tokens.index(gained)
    assert gained.amount == math.log1p(1)
    assert any(token.resource == Resource.RELIC_REWARD_DECK for token in tokens)
    assert SemanticEntityEncoder()(VINTAGE).shape == (64,)
