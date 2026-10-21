"""Ordinary and Elite combat retain the pinned source's default Card Reward."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (DEFAULT_COMBAT_CARD_REWARD, DailyModifier,
                           EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, RunMode,
                           RunRegion, Trigger, UsePotion, begin_combat,
                           claim_normal_card_choice, enter_room, finish_combat,
                           finish_neow_daily_blessing, new_run,
                           open_normal_card_pack, start_neow_daily_blessing, step)
from spire_rl.game.content.board_game.cards import (ANGER, CARDS, CLEAVE,
                                                    DEFEND_RED, STRIKE_RED)
from spire_rl.game.content.board_game.potions import FIRE_POTION


def _won_room(room, *, region=RunRegion.EXORDIUM, daily=False):
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=5, region=region,
                  run_mode=RunMode.DAILY if daily else RunMode.STANDARD,
                  daily_modifiers=(frozenset({DailyModifier.TRANSFORMED})
                                   if daily else frozenset()),
                  normal_reward_deck=(CLEAVE.key, DEFEND_RED.key, ANGER.key),
                  reward_card_catalog=CARDS, potions=(FIRE_POTION,))
    if daily:
        run = finish_neow_daily_blessing(start_neow_daily_blessing(run))
    run = enter_room(run, room)
    won = step(begin_combat(run, EnemyDefinition("reward foe", 1, 0)),
               UsePotion(0))
    assert won.winner == "player"
    return finish_combat(run, won,
                         encounter_reward=EncounterRewardDefinition(
                             "reward foe", gold=2))


def test_ordinary_combat_grants_default_card_pack_alongside_printed_rewards():
    finished = _won_room(RoomKind.COMBAT)
    assert finished.pending_normal_card_packs == 1
    assert finished.pending_gold_rewards == (2,)
    opened = open_normal_card_pack(finished)
    assert opened.pending_normal_card_options == (
        CLEAVE.key, DEFEND_RED.key, ANGER.key)
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck == (STRIKE_RED.key, CLEAVE.key)
    assert claimed.pending_normal_card_packs == 0


def test_later_act_elite_default_card_pack_uses_existing_upgrade_rule():
    finished = _won_room(RoomKind.ELITE, region=RunRegion.CITY)
    assert finished.pending_normal_card_packs == 1
    opened = open_normal_card_pack(finished)
    assert opened.pending_normal_card_preview_keys[0] == CLEAVE.upgrade.key
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck[-1] == CLEAVE.upgrade.key


def test_transformed_replaces_default_combat_card_reward():
    finished = _won_room(RoomKind.COMBAT, daily=True)
    assert finished.pending_normal_card_packs == 0
    assert finished.pending_transform_rewards == 1
    assert finished.normal_reward_deck == (CLEAVE.key, DEFEND_RED.key, ANGER.key)


def test_boss_combat_has_no_default_normal_card_reward():
    finished = _won_room(RoomKind.BOSS)
    assert finished.pending_normal_card_packs == 0
    assert finished.pending_gold_rewards == (2,)


def test_default_reward_rule_encodes_room_timing_and_physical_card_choice():
    tokens = mechanic_tokens(DEFAULT_COMBAT_CARD_REWARD)
    assert {token.room_kind for token in tokens if token.kind == 288} == {
        RoomKind.COMBAT, RoomKind.ELITE}
    assert all(token.trigger == Trigger.COMBAT_REWARD
               for token in tokens if token.kind == 288)
    offer = next(token for token in tokens
                 if token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
                 and token.resource == Resource.NORMAL_REWARD_CARDS)
    assert offer.amount == math.log1p(1)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(DEFAULT_COMBAT_CARD_REWARD).shape == (64,)
