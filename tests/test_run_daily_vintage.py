"""Rulebook v2.30 p21: Vintage changes encounter Relics to Boss relics."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DailyModifier, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, RunMode, UsePotion,
                           begin_combat, claim_relic_reward, enter_room,
                           equip_relic, finish_combat,
                           finish_neow_daily_blessing, new_run,
                           skip_normal_card_pack, skip_relic_reward,
                           start_neow_daily_blessing, step)
from spire_rl.game.content.board_game.cards import CARDS, CLEAVE, STRIKE_RED
from spire_rl.game.content.board_game.potions import FIRE_POTION
from spire_rl.game.content.board_game.relics import ANCHOR, FUSION_HAMMER, ORRERY
from spire_rl.game.daily_modifiers import VINTAGE


def _daily_run(modifiers=(DailyModifier.VINTAGE,)):
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=5,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset(modifiers),
                  normal_reward_deck=(CLEAVE.key,),
                  relic_deck=(ANCHOR.key,),
                  boss_relic_deck=(FUSION_HAMMER.key,),
                  relic_catalog={ANCHOR.key: ANCHOR, ORRERY.key: ORRERY,
                                 FUSION_HAMMER.key: FUSION_HAMMER},
                  potions=(FIRE_POTION,))
    return finish_neow_daily_blessing(start_neow_daily_blessing(run))


def _win_room(run, room, *, relic=True):
    entered = enter_room(run, room)
    won = step(begin_combat(entered, EnemyDefinition("vintage foe", 1, 0)),
               UsePotion(0))
    assert won.winner == "player"
    return finish_combat(entered, won,
                         encounter_reward=EncounterRewardDefinition(
                             "vintage foe", gold=2, relic=relic))


def test_vintage_encounter_replaces_relic_pool_but_keeps_card_reward():
    offered = _win_room(_daily_run(), RoomKind.COMBAT)
    assert offered.pending_normal_card_packs == 1
    assert offered.pending_relic_rewards == (FUSION_HAMMER.key,)
    assert offered.pending_relic_reward_source == "encounter:vintage foe"
    assert offered.pending_gold_rewards == (2,)
    assert offered.normal_reward_deck == (CLEAVE.key,)
    assert offered.relic_deck == (ANCHOR.key,)
    claimed = claim_relic_reward(skip_normal_card_pack(offered), 0)
    assert claimed.relics == (FUSION_HAMMER,)
    assert claimed.boss_relic_deck == ()
    assert claimed.pending_relic_rewards == ()
    assert claimed.pending_gold_rewards == (2,)
    skipped = skip_relic_reward(offered, 0)
    assert skipped.relics == ()
    assert skipped.relic_deck == (ANCHOR.key,)
    assert skipped.boss_relic_deck == (FUSION_HAMMER.key,)


def test_vintage_applies_to_elite_relic_and_not_relic_granted_card_rewards():
    elite = _win_room(_daily_run(), RoomKind.ELITE)
    assert elite.pending_normal_card_packs == 1
    assert elite.pending_relic_rewards == (FUSION_HAMMER.key,)
    from_relic = equip_relic(_daily_run(), ORRERY)
    assert from_relic.pending_normal_card_packs == 4
    assert from_relic.pending_relic_rewards == ()


def test_vintage_does_not_create_a_relic_from_card_only_encounter():
    offered = _win_room(_daily_run(), RoomKind.COMBAT, relic=False)
    assert offered.pending_normal_card_packs == 1
    assert offered.pending_relic_rewards == ()


def test_vintage_and_transformed_can_coexist_for_custom_runs():
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=5,
                  run_mode=RunMode.DAILY,
                  daily_modifiers=frozenset({DailyModifier.VINTAGE,
                                             DailyModifier.TRANSFORMED}))
    started = start_neow_daily_blessing(run)
    assert finish_neow_daily_blessing(started).neow_daily_blessing_resolved


def test_vintage_encodes_encounter_relic_to_boss_pool_replacement():
    tokens = mechanic_tokens(VINTAGE)
    replaced = next(token for token in tokens if token.kind == 289)
    gained = next(token for token in tokens
                  if token.effect_type == EffectType.GAIN_RANDOM_BOSS_RELIC_REWARDS
                  and token.resource == Resource.OWNED_RELICS)
    assert replaced.room_kind == RoomKind.COMBAT
    assert replaced.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
    assert replaced.resource == Resource.RELIC_REWARD_DECK
    assert tokens.index(replaced) < tokens.index(gained)
    assert gained.amount == math.log1p(1)
    assert any(token.resource == Resource.BOSS_RELIC_REWARD_DECK for token in tokens)
    assert SemanticEntityEncoder()(VINTAGE).shape == (64,)
