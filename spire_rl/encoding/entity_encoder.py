"""Shared mechanic tokens for cards and relics, with scalar magnitudes."""

import math
from dataclasses import dataclass, replace
from typing import Sequence

import torch
from torch import Tensor, nn

from spire_rl.game.definitions import ENERGY_CAP, STANCE_RULES, ActKey, BoardGameClass, CardDefinition, CardKind, CardRarity, CardTag, DailyModifier, DamageKind, Effect, EffectType, EncounterDefinition, EncounterRewardDefinition, EnemyDefinition, EventDefinition, OrbDefinition, PotionDefinition, PowerDefinition, RelicDefinition, Resource, RoomKind, RunRegion, Stance, Target, Trigger
from spire_rl.game.neow import (NeowDailyBlessing, NeowDailySealedDeck, NeowOption, NeowQuickStartDieFace,
                                NeowQuickStartOpening,
                                NeowQuickStartPotion,
                                NeowQuickStartRelics,
                                NeowQuickStartBossChest,
                                NeowQuickStartRareCards,
                                NeowQuickStartLaterCards,
                                NeowQuickStartRemoval,
                                NeowQuickStartUpgrades,
                                NeowQuickStartMerchant,
                                NeowQuickStartDestination,
                                NeowQuickStartTransform)
from spire_rl.game.daily_modifiers import DailyModifierDefinition
from spire_rl.game.card_reward_source import CardRewardSource
from spire_rl.game.combat_rewards import CombatCardRewardRule
from spire_rl.game.run_map import (BURNING_ELITE_EFFECT,
                                  EMERALD_KEY_REWARD_EFFECT, MapRoom,
                                  MapRoomObservation)
from spire_rl.game.campfire import CampfireRecall
from spire_rl.game.act_keys import ActFourGate, SapphireKeyChoice
from spire_rl.game.ascension_start import (AscensionMaxHpLoss,
                                          AscensionTransitionHeal,
                                          AscensionStartingCard,
                                          AscensionStartingHpBelowMax)
from spire_rl.game.ascension_boss import DoubleBossRule
from spire_rl.game.act_reward_shuffle import ActCardRewardShuffle

Entity = (CardDefinition | RelicDefinition | EnemyDefinition | PotionDefinition
          | OrbDefinition | PowerDefinition | EncounterRewardDefinition
          | EncounterDefinition | EventDefinition | NeowOption
          | NeowQuickStartOpening | NeowQuickStartTransform
          | NeowQuickStartDieFace | NeowQuickStartPotion
          | NeowQuickStartRelics | NeowQuickStartBossChest
          | NeowQuickStartRareCards
          | NeowQuickStartLaterCards | NeowQuickStartRemoval
          | NeowQuickStartUpgrades | NeowQuickStartMerchant
          | NeowQuickStartDestination | NeowDailyBlessing | NeowDailySealedDeck | MapRoom
          | MapRoomObservation
          | CardRewardSource
          | DailyModifierDefinition
          | CampfireRecall | SapphireKeyChoice | ActFourGate
          | AscensionStartingCard | AscensionMaxHpLoss
          | AscensionStartingHpBelowMax | AscensionTransitionHeal
          | DoubleBossRule | ActCardRewardShuffle | CombatCardRewardRule)


@dataclass(frozen=True)
class MechanicToken:
    kind: int
    entity_type: int = 0
    effect_type: int = 0
    target: int = 0
    trigger: int = 0
    resource: int = 0
    card_tag: int = 0
    card_kind: int = 0
    card_rarity: int = 0
    reward_character: int = 0
    required_character: int = 0
    excluded_character: int = 0
    act_key: int = 0
    damage_kind: int = 0
    max_hand_size: float = 0.0
    hand_size_condition: int = 0
    snapshot_before_effects: int = 0
    enemy_roll_condition: int = 0
    attacks_in_hand_condition: int = 0
    enemy_defeat_condition: int = 0
    retained_last_turn_condition: int = 0
    moved_card_cost_zero: int = 0
    stance: int = 0
    room_kind: int = 0
    pool_group: int = 0
    min_chosen_cards: float = 0.0
    max_enemy_roll: float = 0.0
    min_enemy_roll: float = 0.0
    amount: float = 0.0
    probability: float = 0.0
    strength_multiplier: float = 0.0
    bonus_if_enemy_full_hp: float = 0.0
    bonus_per_strike_in_hand: float = 0.0
    bonus_if_last_discard_cost_zero: float = 0.0
    min_orbs: float = 0.0
    bonus_per_power_played: float = 0.0
    x_repeat_per_energy: float = 0.0
    x_bonus_repeats: float = 0.0
    x_amount_per_energy: float = 0.0
    bonus_per_orb: float = 0.0
    extra_orb_hits: float = 0.0
    max_attacks_in_hand: float = 0.0
    bonus_if_enemy_poisoned: float = 0.0
    bonus_on_first_turn: float = 0.0
    extra_skill_hits: float = 0.0
    min_shivs: float = 0.0
    bonus_if_shivs: float = 0.0
    per_hand_discard: float = 0.0
    min_player_gold: float = 0.0
    bonus_if_player_gold: float = 0.0
    pool_draws: float = 0.0


def _effect_token(effect: Effect) -> MechanicToken:
    return MechanicToken(5, effect_type=int(effect.type), target=int(effect.target),
                         act_key=int(effect.act_key) if effect.act_key is not None else 0,
                         stance=int(effect.stance) if effect.stance is not None else 0,
                         resource=(int(Resource.ACT_KEYS)
                                   if effect.type == EffectType.GAIN_ACT_KEY
                                   else int(Resource.ENEMY_PHASE)
                                   if effect.type == EffectType.CLEAR_ALL_ENEMY_POWERS
                                   else int(Resource.ENEMY_BLOCK if effect.target == Target.ENEMY
                                       else Resource.PLAYER_BLOCK)
                                   if effect.type in (EffectType.CLEAR_BLOCK,
                                                      EffectType.REMOVE_BLOCK)
                                   else int(Resource.ENEMY_WEAK
                                            if effect.target in (Target.ENEMY,
                                                                 Target.ALL_ENEMIES,
                                                                 Target.CHOSEN_ENEMY,
                                                                 Target.ENEMY_ROW,
                                                                 Target.CHOSEN_ENEMY_ROW)
                                            else Resource.PLAYER_WEAK)
                                   if effect.type in (EffectType.APPLY_WEAK,
                                                      EffectType.CLEAR_WEAK)
                                   else int(Resource.ENEMY_VULNERABLE
                                            if effect.target in (Target.ENEMY,
                                                                 Target.ALL_ENEMIES,
                                                                 Target.CHOSEN_ENEMY,
                                                                 Target.ENEMY_ROW,
                                                                 Target.CHOSEN_ENEMY_ROW)
                                            else Resource.PLAYER_VULNERABLE)
                                   if effect.type in (EffectType.APPLY_VULNERABLE,
                                                      EffectType.CLEAR_VULNERABLE)
                                   else int(Resource.PLAYER_VULNERABLE)
                                   if effect.type == EffectType.REDUCE_VULNERABLE
                                   else int(Resource.PLAYER_GOLD)
                                   if (effect.min_player_gold is not None
                                       or effect.type in (EffectType.GAIN_GOLD,
                                                          EffectType.LOSE_GOLD,
                                                          EffectType.LOSE_GOLD_UP_TO,
                                                          EffectType.LOSE_ALL_GOLD,
                                                          EffectType.OFFER_GOLD_REWARD,
                                                          EffectType.PREVENT_GOLD_GAIN))
                                   else int(Resource.OWNED_POTIONS)
                                   if effect.type in (EffectType.GAIN_RANDOM_POTIONS,
                                                      EffectType.PAY_POTION)
                                   else int(Resource.OWNED_RELICS)
                                   if effect.type in (EffectType.GAIN_RANDOM_RELIC_REWARDS,
                                                      EffectType.GAIN_RANDOM_RELIC,
                                                      EffectType.GAIN_RANDOM_BOSS_RELIC,
                                                      EffectType.GAIN_SPECIFIC_RELIC,
                                                      EffectType.PAY_RELIC,
                                                      EffectType.PAY_REVEALED_RELIC,
                                                      EffectType.PAY_RANDOM_RELIC,
                                                      EffectType.PAY_CHOSEN_RELIC,
                                                      EffectType.EXCHANGE_RELIC_FOR_GOLD)
                                   else int(Resource.MAP_PATHS)
                                   if effect.type in (EffectType.IGNORE_MAP_PATHS,
                                                      EffectType.TELEPORT_TO_HIGHER_MAP_ROOM)
                                   else int(Resource.PLAYER_GOLD)
                                   if effect.type == EffectType.OFFER_COURIER_PURCHASE
                                   else int(Resource.RARE_REWARD_CARDS)
                                   if effect.type in (EffectType.OFFER_RARE_CARD_CHOICE,
                                                      EffectType.GAIN_RANDOM_RARE_CARDS)
                                   else int(Resource.COLORLESS_REWARD_CARDS)
                                   if effect.type in (EffectType.OFFER_COLORLESS_CARD_PACKS,
                                                      EffectType.GAIN_RANDOM_COLORLESS_CARDS,
                                                      EffectType.REVEAL_RANDOM_COLORLESS_CARDS)
                                   else int(Resource.CARD_LIBRARY)
                                   if effect.type in (EffectType.REVEAL_DUPLICATE_RANDOM_CARD,
                                                      EffectType.GAIN_DUPLICATE_RANDOM_CARD)
                                   else int(Resource.NORMAL_REWARD_CARDS)
                                   if effect.type in (EffectType.OFFER_NORMAL_CARD_PACKS,
                                                      EffectType.OFFER_NORMAL_CARD_CHOICE,
                                                      EffectType.GAIN_RANDOM_NORMAL_CARDS)
                                   else int(Resource.CURSE_REWARD_CARDS)
                                   if effect.type == EffectType.DRAW_ROTATING_CURSE
                                   else int(Resource.CARDS_PLAYED_THIS_TURN)
                                   if effect.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST
                                   else int(Resource.ATTACKS_PLAYED_THIS_TURN)
                                   if effect.type == EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED
                                   else int(Resource.ENEMIES_ATTACKING)
                                   if effect.type == EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY
                                   else int(Resource.LIVING_ENEMIES)
                                   if effect.type == EffectType.SUMMON_ENEMY
                                   else int(Resource.ENEMY_ROW)
                                   if effect.type == EffectType.RESOLVE_FACING_EFFECTS
                                   else int(Resource.CARD_COST)
                                   if effect.type in (EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS,
                                                      EffectType.GRANT_NEXT_CARD_FREE,
                                                      EffectType.GRANT_NEXT_ATTACK_FREE)
                                   else int(Resource.OUTGOING_NORMAL_DAMAGE)
                                   if effect.type == EffectType.GAIN_CARD_DAMAGE_BONUS
                                   else int(Resource.PLAYER_BLOCK)
                                   if effect.type == EffectType.GAIN_CARD_BLOCK_BONUS
                                   else int(Resource.HAND_CARDS)
                                   if effect.type == EffectType.MAKE_CURRENT_HAND_FREE
                                   else int(Resource.HAND_CARDS)
                                   if effect.type == EffectType.GAIN_BLOCK_PER_CARD_IN_HAND
                                   else int(Resource.PLAYER_STANCE)
                                   if effect.type == EffectType.CHANGE_STANCE
                                   else int(Resource.TURN_NUMBER)
                                   if effect.type == EffectType.APPLY_TIMED_POWER
                                   else int(Resource.ENEMY_HP)
                                   if (effect.requires_enemy_dead or
                                       effect.type == EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST)
                                   else int(Resource.PLAYER_MAX_HP)
                                   if effect.type == EffectType.SET_MAX_HP
                                   else int(Resource.MASTER_DECK_CARDS)
                                   if effect.type in (EffectType.OFFER_MASTER_DECK_CARD_REMOVAL,
                                                      EffectType.REMOVE_MASTER_DECK_CARDS,
                                                      EffectType.REMOVE_ALL_MASTER_DECK_CURSES,
                                                      EffectType.REMOVE_FIRST_TAGGED_CARD,
                                                      EffectType.REMOVE_REVEALED_MASTER_DECK_CARD,
                                                      EffectType.TRANSFORM_MASTER_DECK_CARDS,
                                                      EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS,
                                                      EffectType.UPGRADE_MASTER_DECK_CARDS,
                                                      EffectType.UPGRADE_RANDOM_MASTER_DECK_CARDS,
                                                      EffectType.OFFER_MASTER_DECK_CARD_UPGRADE,
                                                      EffectType.UPGRADE_FIRST_MASTER_DECK_CARD,
                                                      EffectType.GAIN_RANDOM_CURSES,
                                                      EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST,
                                                      EffectType.GAIN_ROTATING_CURSES,
                                                      EffectType.OBTAIN_PENDING_CURSE)
                                   else int(Resource.ORB_SLOTS)
                                   if effect.type in (EffectType.INCREASE_ORB_SLOTS,
                                                      EffectType.ENSURE_MIN_ORB_SLOTS)
                                   else int(Resource.ENERGY)
                                   if effect.type in (EffectType.GAIN_ENERGY,
                                                      EffectType.LOSE_ENERGY,
                                                      EffectType.MULTIPLY_ENERGY,
                                                      EffectType.GAIN_ENERGY_PER_TURN,
                                                      EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY,
                                                      EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY)
                                   else int(Resource.DIE_ROLL)
                                   if effect.type in (EffectType.ROLL_EVENT_DIE,
                                                      EffectType.ROLL_EVENT_DIE_FACE,
                                                      EffectType.REROLL_DIE,
                                                      EffectType.REROLL_ENEMY_DIE,
                                                      EffectType.SELECT_DIE_ROLL,
                                                      EffectType.ADJUST_DIE_UP,
                                                      EffectType.ADJUST_DIE_DOWN)
                                   else int(Resource.DIE_ABILITY)
                                   if effect.type in (EffectType.GRANT_DIE_COPY_ANY,
                                                      EffectType.CLEAR_DIE_COPY_ANY,
                                                      EffectType.GRANT_DIE_COPY_TWO,
                                                      EffectType.CLEAR_DIE_COPY_TWO)
                                   else int(Resource.ATTACK_REPLAYS)
                                   if effect.type in (EffectType.GRANT_ATTACK_REPLAY,
                                                      EffectType.CLEAR_ATTACK_REPLAY,
                                                      EffectType.GRANT_ATTACK_TRIPLE,
                                                      EffectType.CLEAR_ATTACK_TRIPLE)
                                   else int(Resource.SKILL_REPLAYS)
                                   if effect.type in (EffectType.GRANT_SKILL_REPLAY,
                                                      EffectType.CLEAR_SKILL_REPLAY)
                                   else int(Resource.ECHO_FORM_USES)
                                   if effect.type in (EffectType.GAIN_ECHO_FORM,
                                                      EffectType.REFRESH_ECHO_FORM)
                                   else int(Resource.PLAYER_BLOCK)
                                   if effect.type == EffectType.GAIN_BLOCK_RETENTION
                                   else int(Resource.ENEMY_STRENGTH
                                            if effect.target == Target.ENEMY
                                            else Resource.PLAYER_STRENGTH)
                                   if effect.type in (EffectType.GAIN_STRENGTH,
                                                      EffectType.GAIN_TEMP_STRENGTH,
                                                      EffectType.DOUBLE_STRENGTH,
                                                      EffectType.GAIN_NEXT_ATTACK_STRENGTH,
                                                      EffectType.GAIN_RITUAL,
                                                      EffectType.GAIN_DEMON_FORM)
                                   else int(Resource.PLAYER_DEXTERITY)
                                   if effect.type in (EffectType.GAIN_DEXTERITY,
                                                      EffectType.LOSE_DEXTERITY)
                                   else int(Resource.HAND_CARDS)
                                   if effect.type in (EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                                                      EffectType.DRAW_TO_HAND_SIZE,
                                                      EffectType.DISCARD_HAND_AND_DRAW,
                                                      EffectType.DISCARD_CHOSEN_HAND,
                                                      EffectType.DISCARD_ANY_HAND,
                                                      EffectType.EXHAUST_CHOSEN_CARDS,
                                                      EffectType.DRAW_THEN_DISCARD_CHOICE,
                                                      EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP,
                                                      EffectType.GAIN_CHOSEN_RETAIN,
                                                      EffectType.GAIN_TEMP_CHOSEN_RETAIN,
                                                      EffectType.GAIN_TEMP_RETAIN_ALL)
                                   else int(Resource.DRAW_PILE_CARDS)
                                   if effect.type in (EffectType.DRAW_CARDS,
                                                      EffectType.DRAW_CARDS_IF_FIRST_PLAY,
                                                      EffectType.GAIN_DRAW_PER_TURN,
                                                      EffectType.EXHAUST_DRAW_PILE,
                                                      EffectType.ADD_TO_DRAW_TOP,
                                                      EffectType.ADD_TO_DRAW_RANDOM,
                                                      EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL,
                                                      EffectType.SEARCH_DRAW_TO_HAND,
                                                      EffectType.SEARCH_DRAW_TO_PLAY_TWICE,
                                                      EffectType.SHUFFLE_DRAW_PILE,
                                                      EffectType.SCRY)
                                   else int(Resource.PLAYER_HP)
                                   if effect.type in (EffectType.SET_HP_LOSS_CAP,
                                                      EffectType.CLEAR_HP_LOSS_CAP,
                                                      EffectType.LOSE_HP,
                                                      EffectType.TAKE_NORMAL_DAMAGE,
                                                      EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP,
                                                      EffectType.HEAL_TO_HP,
                                                      EffectType.HEAL,
                                                      EffectType.HEAL_TO_MAX_HP)
                                   else int(Resource.TURN_NUMBER)
                                   if effect.bonus_on_first_turn
                                   else int(Resource.ENEMY_INTENDED_HITS)
                                   if effect.type == EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT
                                   else int(Resource.ENEMY_POISON)
                                   if (effect.type in (EffectType.APPLY_POISON,
                                                       EffectType.MULTIPLY_POISON,
                                                       EffectType.PROC_POISON)
                                       or effect.bonus_if_enemy_poisoned
                                       or effect.bonus_per_enemy_poison)
                                   else int(Resource.ENEMY_WEAK)
                                   if effect.bonus_per_enemy_weak
                                   else int(Resource.EXHAUST_PILE_CARDS)
                                   if effect.type in (EffectType.DRAW_PER_EXHAUST_CARD,
                                                      EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE)
                                   else int(Resource.DISCARD_PILE_CARDS)
                                   if (effect.bonus_if_last_discard_cost_zero
                                       or effect.type in (EffectType.MOVE_CHOSEN_DISCARD_TO_DRAW_TOP,
                                                      EffectType.MOVE_CHOSEN_DISCARD_TO_HAND,
                                                      EffectType.MOVE_MATCHING_COST_DISCARD_TO_HAND,
                                                      EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND,
                                                      EffectType.EXHAUST_SELF_FROM_DISCARD))
                                   else int(Resource.EXHAUST_PILE_CARDS)
                                   if effect.type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND
                                   else int(Resource.CARDS_DISCARDED_THIS_TURN)
                                   if effect.type in (EffectType.GAIN_ENERGY_IF_DISCARDED_THIS_TURN,
                                                      EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN)
                                   else int(Resource.HAND_SKILL_CARDS)
                                   if effect.type == EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND
                                   else int(Resource.HAND_ATTACK_CARDS)
                                   if effect.type == EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND
                                   else int(Resource.SHIVS)
                                   if effect.type in (EffectType.GAIN_SHIV,
                                                      EffectType.GAIN_SHIV_DAMAGE_BONUS,
                                                      EffectType.THROW_ALL_SHIVS)
                                   or effect.min_shivs or effect.bonus_if_shivs
                                   else int(Resource.MIRACLES)
                                   if effect.type == EffectType.GAIN_MIRACLES
                                   else int(effect.repeat_resource)
                                   if effect.repeat_resource is not None
                                   else int(Resource.ORBS_IN_PLAY)
                                   if effect.bonus_per_orb or effect.type in (
                                       EffectType.CHANNEL_ORB, EffectType.EVOKE_ORB,
                                       EffectType.RECURSE_ORB, EffectType.REMOVE_ALL_ORBS,
                                       EffectType.EVOKE_ALL_ORBS,
                                       EffectType.DEAL_DAMAGE_PER_ORB, EffectType.DRAW_PER_ORB_TYPE)
                                   else int(Resource.HAND_CARDS_EXHAUSTED)
                                   if effect.type in (EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                                                      EffectType.GAIN_BLOCK_PER_HAND_EXHAUSTED)
                                   else int(Resource.PLAYER_BLOCK)
                                   if effect.type in (EffectType.GAIN_BLOCK_IF_NO_BLOCK,
                                                      EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                                      EffectType.DOUBLE_BLOCK,
                                                      EffectType.GAIN_BARRICADE,
                                                      EffectType.GAIN_BLOCK_RETENTION)
                                   else int(Resource.PLAYER_BLOCK)
                                   if effect.type in (EffectType.GAIN_BLOCK,
                                                      EffectType.GAIN_METALLICIZE)
                                   and effect.target in (Target.SELF, Target.PLAYER,
                                                         Target.ANY_PLAYER)
                                   else int(Resource.ENEMY_BLOCK)
                                   if effect.type == EffectType.GAIN_BLOCK
                                   and effect.target in (Target.ENEMY, Target.ALL_ENEMIES,
                                                         Target.SUMMONER)
                                   else int(Resource.ENEMY_HP)
                                   if effect.type == EffectType.DEAL_DAMAGE
                                   and effect.target in (Target.ENEMY, Target.CHOSEN_ENEMY,
                                                         Target.ALL_ENEMIES,
                                                         Target.OTHER_ENEMY, Target.ENEMY_ROW,
                                                         Target.CHOSEN_ENEMY_ROW,
                                                         Target.OTHER_ENEMIES,
                                                         Target.OTHER_ATTACKING_ENEMIES,
                                                         Target.SUMMONER)
                                   else int(Resource.PLAYER_HP)
                                   if effect.type == EffectType.DEAL_DAMAGE
                                   and effect.target in (Target.SELF, Target.PLAYER,
                                                         Target.ANY_PLAYER,
                                                         Target.ALL_PLAYERS)
                                   else 0),
                         damage_kind=(int(effect.damage_kind)
                                     if effect.type in (EffectType.DEAL_DAMAGE,
                                                        EffectType.TAKE_NORMAL_DAMAGE,
                                                        EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP,
                                                        EffectType.DEAL_DAMAGE_PER_RESOURCE,
                                                         EffectType.DEAL_DAMAGE_EQUAL_HAND_SIZE,
                                                         EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                                         EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                                                         EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                                                         EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                                                         EffectType.DEAL_DAMAGE_PER_ORB,
                                                         EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND,
                                                         EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT)
                                      else 0),
                         trigger=(int(Trigger.END_TURN) if effect.type in
                                  (EffectType.GAIN_ORB_LOOP, EffectType.GAIN_CHOSEN_RETAIN,
                                   EffectType.GAIN_TEMP_CHOSEN_RETAIN,
                                   EffectType.GAIN_TEMP_RETAIN_ALL)
                                  else int(Trigger.TURN_START)
                                  if effect.type == EffectType.GAIN_BLOCK_RETENTION
                                  else int(Trigger.ATTACK_CARD_PLAYED)
                                  if effect.type == EffectType.GAIN_NEXT_ATTACK_STRENGTH
                                  else int(Trigger.ENEMY_HIT_SURVIVE)
                                  if effect.type == EffectType.GAIN_CURL_UP
                                  else int(Trigger.ENEMY_TURN_END_AFTER_FIRST)
                                  if effect.type == EffectType.GAIN_RITUAL else 0),
                         card_tag=int(effect.required_card_tag or 0),
                         card_rarity=int(effect.required_selected_card_rarity or 0),
                         reward_character=int(effect.reward_character or 0),
                         card_kind=(int(CardKind.CURSE)
                                    if effect.type in (EffectType.GAIN_RANDOM_CURSES,
                                                       EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST,
                                                       EffectType.GAIN_ROTATING_CURSES,
                                                       EffectType.DRAW_ROTATING_CURSE,
                                                       EffectType.OBTAIN_PENDING_CURSE,
                                                       EffectType.REMOVE_ALL_MASTER_DECK_CURSES)
                                    else int(effect.required_card_kind)
                                    if effect.required_card_kind is not None
                                    else int(CardKind.SKILL)
                                    if effect.type in (EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL,
                                                       EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)
                                    else int(CardKind.ATTACK)
                                    if effect.type in (EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS,
                                                       EffectType.GRANT_NEXT_ATTACK_FREE)
                                    else int(effect.card.kind or 0)
                                    if effect.card is not None
                                    else 0),
                         amount=(math.log1p(1 / effect.amount)
                                 if effect.type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP
                                 else math.copysign(math.log1p(abs(effect.amount)),
                                                    effect.amount)),
                         strength_multiplier=(math.log1p(effect.strength_multiplier)
                                              if effect.type in (EffectType.DEAL_DAMAGE,
                                                                 EffectType.DEAL_DAMAGE_PER_RESOURCE,
                                                                 EffectType.DEAL_DAMAGE_EQUAL_BLOCK,
                                                                 EffectType.DEAL_DAMAGE_PER_ATTACK_PLAYED,
                                                                 EffectType.DEAL_DAMAGE_PER_HAND_EXHAUSTED,
                                                                 EffectType.DEAL_DAMAGE_EQUAL_EXHAUST_PILE,
                                                                 EffectType.DEAL_DAMAGE_PER_ORB,
                                                                 EffectType.DEAL_DAMAGE_PER_SKILL_IN_HAND)
                                              else 0.0),
                         bonus_if_enemy_full_hp=math.log1p(effect.bonus_if_enemy_full_hp),
                         min_player_gold=(math.log1p(effect.min_player_gold)
                                          if effect.min_player_gold is not None else 0.0),
                         bonus_if_player_gold=math.log1p(effect.bonus_if_player_gold),
                         bonus_per_strike_in_hand=math.log1p(effect.bonus_per_strike_in_hand),
                         bonus_if_last_discard_cost_zero=math.log1p(
                             effect.bonus_if_last_discard_cost_zero),
                         min_orbs=math.log1p(effect.min_orbs),
                         bonus_per_power_played=math.log1p(effect.bonus_per_power_played),
                         bonus_if_enemy_poisoned=math.log1p(effect.bonus_if_enemy_poisoned),
                         bonus_on_first_turn=math.log1p(effect.bonus_on_first_turn),
                         bonus_per_orb=math.log1p(effect.bonus_per_orb),
                         extra_orb_hits=math.log1p(effect.extra_orb_hits),
                         extra_skill_hits=math.log1p(effect.extra_skill_hits),
                         min_shivs=math.log1p(effect.min_shivs),
                         bonus_if_shivs=math.log1p(effect.bonus_if_shivs),
                         per_hand_discard=math.log1p(effect.per_hand_discard),
                         x_repeat_per_energy=math.log1p(effect.x_repeat_per_energy),
                         x_bonus_repeats=math.log1p(effect.x_bonus_repeats),
                         x_amount_per_energy=math.log1p(effect.x_amount_per_energy),
                         max_hand_size=(math.log1p(effect.max_hand_size)
                                        if effect.max_hand_size is not None else 0.0),
                         hand_size_condition=int(effect.max_hand_size is not None),
                         snapshot_before_effects=int(effect.snapshot_before_effects),
                         enemy_roll_condition=int(effect.max_enemy_roll is not None
                                                  or effect.min_enemy_roll is not None),
                         attacks_in_hand_condition=int(effect.max_attacks_in_hand is not None),
                         enemy_defeat_condition=int(effect.requires_enemy_dead or
                                                    effect.requires_previous_damage_kill),
                         retained_last_turn_condition=int(effect.requires_retained_last_turn),
                         moved_card_cost_zero=int(effect.make_moved_card_free),
                         min_chosen_cards=math.log1p(effect.min_chosen_cards),
                         max_enemy_roll=(math.log1p(effect.max_enemy_roll)
                                         if effect.max_enemy_roll is not None else 0.0),
                         min_enemy_roll=(math.log1p(effect.min_enemy_roll)
                                         if effect.min_enemy_roll is not None else 0.0),
                         max_attacks_in_hand=(math.log1p(effect.max_attacks_in_hand)
                                              if effect.max_attacks_in_hand is not None else 0.0))


def _orb_tokens(orb: OrbDefinition) -> tuple[MechanicToken, ...]:
    def orb_effect_token(effect: Effect) -> MechanicToken:
        if effect.type == EffectType.DEAL_DAMAGE:
            effect = replace(effect, damage_kind=DamageKind.THORNS)
        return _effect_token(effect)

    return (MechanicToken(1), MechanicToken(2, entity_type=5),
            *((MechanicToken(19, amount=math.log1p(orb.max_count_with_empty_slots)),)
              if orb.max_count_with_empty_slots is not None else ()),
            *((MechanicToken(21),) if not orb.loop_eligible else ()),
            MechanicToken(4, trigger=int(Trigger.ORB_PASSIVE), probability=1.0),
            *(orb_effect_token(effect) for effect in orb.passive_effects),
            MechanicToken(4, trigger=int(Trigger.ORB_EVOKE), probability=1.0),
            *(orb_effect_token(effect) for effect in orb.evoke_effects))


def _power_tokens(power: PowerDefinition) -> tuple[MechanicToken, ...]:
    tokens = [MechanicToken(1), MechanicToken(2, entity_type=6)]
    if power.marks_first_defeat_revival:
        tokens.append(MechanicToken(176, trigger=int(Trigger.ENEMY_DEFEATED),
                                    resource=int(Resource.ENEMY_PHASE)))
    if power.marks_block_break_mode_shift:
        tokens.append(MechanicToken(178,
                                    trigger=int(Trigger.ENEMY_BLOCK_BROKEN),
                                    resource=int(Resource.ENEMY_BLOCK)))
    if power.marks_different_enemy_rows:
        tokens.append(MechanicToken(181, resource=int(Resource.ENEMY_ROW)))
    if power.free_skills:
        tokens.append(MechanicToken(62, card_kind=int(CardKind.SKILL),
                                    resource=int(Resource.ENERGY)))
    if power.exhaust_skills_on_play:
        tokens.append(MechanicToken(63, card_kind=int(CardKind.SKILL),
                                    trigger=int(Trigger.SKILL_CARD_PLAYED),
                                    resource=int(Resource.EXHAUST_PILE_CARDS)))
    if power.blocks_card_play:
        tokens.append(MechanicToken(89, resource=int(Resource.HAND_CARDS)))
    if power.defer_stacks_until_end_turn:
        tokens.append(MechanicToken(90, trigger=int(Trigger.END_TURN)))
    if power.retained_card_cost_discount_per_stack:
        tokens.append(MechanicToken(
            91, resource=int(Resource.ENERGY), trigger=int(Trigger.TURN_START),
            amount=math.log1p(power.retained_card_cost_discount_per_stack)))
        tokens.append(MechanicToken(25))
    if power.is_minion:
        tokens.append(MechanicToken(66, target=int(Target.ENEMY)))
    if power.wrath_normal_damage_bonus_per_stack:
        tokens.append(MechanicToken(81, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(Target.ENEMY),
                                    damage_kind=int(DamageKind.NORMAL),
                                    resource=int(Resource.PLAYER_STANCE),
                                    stance=int(Stance.WRATH),
                                    amount=math.log1p(
                                        power.wrath_normal_damage_bonus_per_stack)))
        tokens.append(MechanicToken(25))
    if power.prevent_hp_loss:
        tokens.append(MechanicToken(43, resource=int(Resource.PLAYER_HP),
                                    amount=math.log1p(1)))
    if power.exhaust_source_on_depletion:
        tokens.append(MechanicToken(44, resource=int(Resource.EXHAUST_PILE_CARDS)))
    if power.exhaust_source_on_expiry:
        tokens.append(MechanicToken(96, resource=int(Resource.EXHAUST_PILE_CARDS)))
    if power.remove_power_play_count_on_expiry:
        tokens.append(MechanicToken(97, resource=int(Resource.POWERS_PLAYED_THIS_COMBAT)))
    if power.skip_final_timed_trigger:
        tokens.append(MechanicToken(105, trigger=int(Trigger.TURN_START_AFTER_DRAW),
                                    resource=int(Resource.TURN_NUMBER)))
    if power.replace_stacks_on_apply:
        tokens.append(MechanicToken(112, trigger=int(Trigger.POWER_STACK)))
    if power.next_card_energy_cost_per_stack:
        tokens.append(MechanicToken(113, resource=int(Resource.ENERGY),
                                    trigger=int(Trigger.CARD_PLAYED),
                                    amount=math.log1p(power.next_card_energy_cost_per_stack)))
    if power.consume_on_card_play:
        tokens.append(MechanicToken(114, trigger=int(Trigger.CARD_PLAYED)))
    if power.reset_stacks_after_card_play is not None:
        reset = power.reset_stacks_after_card_play
        tokens.append(MechanicToken(309, trigger=int(Trigger.CARD_PLAYED),
                                    resource=int(Resource.ENERGY),
                                    amount=math.copysign(math.log1p(abs(reset)), reset)))
    if power.timed_trigger_on_expiry_only:
        tokens.append(MechanicToken(111,
                                    trigger=int(power.triggered_effects[0].trigger),
                                    resource=int(Resource.TURN_NUMBER)))
    if power.incoming_normal_attack_damage_bonus_per_stack:
        tokens.append(MechanicToken(
            106, effect_type=int(EffectType.DEAL_DAMAGE), target=int(Target.ENEMY),
            resource=int(Resource.ENEMY_HP),
            amount=math.log1p(power.incoming_normal_attack_damage_bonus_per_stack)))
        tokens.append(MechanicToken(25))
    if power.incoming_normal_damage_cap is not None:
        tokens.append(MechanicToken(
            108, effect_type=int(EffectType.DEAL_DAMAGE), target=int(Target.ENEMY),
            resource=int(Resource.ENEMY_HP), damage_kind=int(DamageKind.NORMAL),
            amount=math.log1p(power.incoming_normal_damage_cap)))
    if power.zero_non_hp_loss_damage:
        tokens.append(MechanicToken(122, target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_HP)))
    if power.orb_damage_all_enemies is not None:
        tokens.append(MechanicToken(124, target=int(Target.ALL_ENEMIES),
                                    resource=int(Resource.ORBS_IN_PLAY)))
        tokens.extend(_orb_tokens(power.orb_damage_all_enemies))
    if power.orb_damage_chosen_row is not None:
        tokens.append(MechanicToken(124, target=int(Target.CHOSEN_ENEMY_ROW),
                                    resource=int(Resource.ORBS_IN_PLAY)))
        tokens.extend(_orb_tokens(power.orb_damage_chosen_row))
    if power.status_effect == EffectType.APPLY_WEAK:
        tokens.append(MechanicToken(126, effect_type=int(EffectType.APPLY_WEAK),
                                    target=int(Target.SELF)))
        tokens.append(MechanicToken(127, effect_type=int(EffectType.DEAL_DAMAGE),
                                    damage_kind=int(DamageKind.NORMAL),
                                    resource=int(Resource.OUTGOING_NORMAL_DAMAGE),
                                    amount=math.log1p(1)))
    if power.status_effect == EffectType.APPLY_VULNERABLE:
        tokens.append(MechanicToken(126, effect_type=int(EffectType.APPLY_VULNERABLE),
                                    target=int(Target.SELF)))
        tokens.append(MechanicToken(128, effect_type=int(EffectType.DEAL_DAMAGE),
                                    damage_kind=int(DamageKind.NORMAL),
                                    resource=int(Resource.INCOMING_NORMAL_DAMAGE),
                                    amount=math.log1p(2)))
    if power.tracks_player_dexterity:
        tokens.append(MechanicToken(129, effect_type=int(EffectType.GAIN_BLOCK),
                                    target=int(Target.SELF),
                                    resource=int(Resource.PLAYER_DEXTERITY),
                                    amount=math.log1p(1)))
    if power.enemy_hp_loss_budget:
        tokens.append(MechanicToken(130, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_BLOCK)))
        tokens.append(MechanicToken(131, effect_type=int(EffectType.LOSE_HP),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_HP)))
    if power.reapply_stacks is not None:
        tokens.append(MechanicToken(132, amount=math.log1p(power.reapply_stacks)))
    if power.card_play_budget:
        tokens.append(MechanicToken(133, trigger=int(Trigger.CARD_PLAYED),
                                    resource=int(Resource.CARD_PLAYS_REMAINING),
                                    amount=math.log1p(1)))
        tokens.append(MechanicToken(134, resource=int(Resource.CARD_PLAYS_REMAINING)))
    if power.prevents_weak:
        tokens.append(MechanicToken(136, effect_type=int(EffectType.APPLY_WEAK),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_WEAK)))
    if power.escape_gold_loss_per_stack:
        tokens.append(MechanicToken(137, trigger=int(Trigger.ENEMY_ESCAPE),
                                    resource=int(Resource.PLAYER_GOLD),
                                    amount=math.log1p(power.escape_gold_loss_per_stack)))
    if power.negate_incoming_damage:
        tokens.append(MechanicToken(142, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_BLOCK)))
        tokens.append(MechanicToken(142, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_HP)))
    if power.negate_incoming_hp_loss:
        tokens.append(MechanicToken(315, effect_type=int(EffectType.LOSE_HP),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_HP)))
    if power.enemy_attack_bonus_per_player_power_in_play:
        tokens.append(MechanicToken(
            295, effect_type=int(EffectType.DEAL_DAMAGE),
            target=int(Target.PLAYER), damage_kind=int(DamageKind.NORMAL),
            resource=int(Resource.PLAYER_POWERS_IN_PLAY),
            amount=math.log1p(power.enemy_attack_bonus_per_player_power_in_play)))
    if power.enemy_turn_ends_to_expire is not None:
        tokens.append(MechanicToken(143, trigger=int(Trigger.ENEMY_TURN_END),
                                    resource=int(Resource.TURN_NUMBER),
                                    amount=math.log1p(power.enemy_turn_ends_to_expire)))
    if power.decrement_stacks_on_enemy_turn_end:
        tokens.append(MechanicToken(144, trigger=int(Trigger.ENEMY_TURN_END),
                                    resource=int(Resource.TURN_NUMBER),
                                    amount=math.log1p(1)))
    if power.defeat_enemy_when_stacks_expire:
        tokens.append(MechanicToken(109, trigger=int(Trigger.ENEMY_TURN_END),
                                    effect_type=int(EffectType.DEFEAT_SELF),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.TURN_NUMBER)))
    if power.revive_if_group_survives_hp:
        tokens.append(MechanicToken(163, trigger=int(Trigger.ROUND_END),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_HP),
                                    amount=math.log1p(power.revive_if_group_survives_hp)))
        tokens.append(MechanicToken(164, trigger=int(Trigger.ENEMY_DEFEATED),
                                    resource=int(Resource.LIVING_ENEMIES),
                                    amount=math.log1p(1)))
    if power.expires_after_end_turn:
        tokens.append(MechanicToken(54, trigger=int(Trigger.END_TURN)))
    if power.expires_on_manual_card_play:
        tokens.append(MechanicToken(185, trigger=int(Trigger.CARD_PLAYED)))
    if power.max_stacks is not None:
        tokens.append(MechanicToken(
            29, resource=int(power.shared_pool_resource or 0),
            amount=math.log1p(power.max_stacks)))
    if power.min_stacks is not None:
        tokens.append(MechanicToken(302, amount=-math.log1p(-power.min_stacks)))
    if power.stack_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.POWER_STACK)))
        for effect in power.stack_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if power.active_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.POWER_ACTIVATE)))
        tokens.append(MechanicToken(45, amount=math.log1p(power.active_uses_per_turn)))
        if power.auto_activate_at_end_turn:
            tokens.append(MechanicToken(46, trigger=int(Trigger.END_TURN)))
        if power.active_scales_with_stacks:
            tokens.append(MechanicToken(25))
        for effect in power.active_effects:
            tokens.extend(_nested_effect_tokens(effect))
    for triggered in power.triggered_effects:
        tokens.append(MechanicToken(4, trigger=int(triggered.trigger),
                                    probability=triggered.probability))
        if triggered.requires_character is not None:
            tokens.append(MechanicToken(312, required_character=int(triggered.requires_character)))
        for roll in triggered.requires_die_rolls:
            tokens.append(MechanicToken(187, trigger=int(Trigger.DIE_LOCK),
                                        resource=int(Resource.DIE_ROLL),
                                        amount=math.log1p(roll)))
        if triggered.requires_stance is not None:
            tokens.append(MechanicToken(80, resource=int(Resource.PLAYER_STANCE),
                                        stance=int(triggered.requires_stance)))
        if triggered.requires_living_enemy:
            tokens.append(MechanicToken(28))
        if triggered.requires_combat_continuing:
            tokens.append(MechanicToken(306, trigger=int(triggered.trigger),
                                        resource=int(Resource.LIVING_ENEMIES)))
        if triggered.requires_attack:
            tokens.append(MechanicToken(299, trigger=int(Trigger.ATTACK_CARD_PLAYED)))
        if triggered.requires_other_living_enemy:
            tokens.append(MechanicToken(162, trigger=int(Trigger.ENEMY_DEFEATED),
                                        resource=int(Resource.LIVING_ENEMIES),
                                        amount=math.log1p(1)))
        if triggered.defer_to_action_end:
            tokens.append(MechanicToken(40))
        if triggered.replace_deferred_from_same_source:
            tokens.append(MechanicToken(107))
        if triggered.scale_with_power_stacks:
            tokens.append(MechanicToken(25))
        if triggered.scale_with_trigger_amount:
            resource = (Resource.ENEMY_HP if triggered.trigger in (
                        Trigger.ENEMY_HP_LOST, Trigger.ENEMY_DAMAGE_HP_LOST)
                        else Resource.ENEMY_DEBUFF_TOKENS)
            tokens.append(MechanicToken(59, resource=int(resource)))
        if triggered.max_triggers_per_turn is not None:
            tokens.append(MechanicToken(60, resource=int(Resource.TRIGGER_USES_THIS_TURN),
                                        amount=math.log1p(triggered.max_triggers_per_turn)))
        if triggered.max_triggers_per_combat is not None:
            tokens.append(MechanicToken(68, resource=int(Resource.TRIGGER_USES_THIS_COMBAT),
                                        amount=math.log1p(triggered.max_triggers_per_combat)))
        if triggered.max_player_block_exclusive is not None:
            tokens.append(MechanicToken(61, resource=int(Resource.PLAYER_BLOCK),
                                        amount=math.log1p(triggered.max_player_block_exclusive)))
        if triggered.max_player_hp_exclusive is not None:
            tokens.append(MechanicToken(70, resource=int(Resource.PLAYER_HP),
                                        amount=math.log1p(triggered.max_player_hp_exclusive)))
        if triggered.drawn_card_kinds or triggered.drawn_card_tags:
            tokens.append(MechanicToken(53))
            tokens.extend(MechanicToken(52, card_kind=int(kind))
                          for kind in triggered.drawn_card_kinds)
            tokens.extend(MechanicToken(301, card_tag=int(tag))
                          for tag in triggered.drawn_card_tags)
        for effect in triggered.effects:
            tokens.extend(_nested_effect_tokens(effect))
    return tuple(tokens)


def _nested_effect_tokens(effect: Effect) -> tuple[MechanicToken, ...]:
    tokens = [_effect_token(effect)]
    if effect.requires_purgeable_master_deck_card:
        tokens.append(MechanicToken(316,
                                    resource=int(Resource.MASTER_DECK_CARDS),
                                    amount=math.log1p(1)))
    if effect.excludes_character is not None:
        tokens.append(MechanicToken(313, excluded_character=int(effect.excludes_character)))
    if effect.type == EffectType.DRAW_CARDS_IF_FIRST_PLAY:
        tokens.append(MechanicToken(308,
                                    resource=int(Resource.CARDS_PLAYED_THIS_TURN)))
    if effect.min_orbs:
        tokens.append(MechanicToken(307, resource=int(Resource.ORBS_IN_PLAY),
                                    amount=math.log1p(effect.min_orbs)))
    if effect.type in (EffectType.GAIN_METALLICIZE,
                       EffectType.GAIN_DEMON_FORM):
        block = effect.type == EffectType.GAIN_METALLICIZE
        tokens.append(MechanicToken(
            305,
            effect_type=int(EffectType.GAIN_BLOCK if block else EffectType.GAIN_STRENGTH),
            target=int(effect.target),
            trigger=int(Trigger.END_TURN if block else Trigger.TURN_START),
            resource=int(Resource.PLAYER_BLOCK if block else Resource.PLAYER_STRENGTH),
            amount=math.log1p(effect.amount)))
    if effect.type == EffectType.SET_HP_LOSS_CAP:
        tokens.append(MechanicToken(303,
                                    resource=int(Resource.PLAYER_HP_LOST_THIS_TURN)))
    if effect.target == Target.CHOSEN_ENEMY_ROW:
        tokens.append(MechanicToken(300, target=int(Target.CHOSEN_ENEMY_ROW),
                                    resource=int(Resource.ENEMY_ROW)))
    if effect.type == EffectType.ROLL_EVENT_DIE:
        tokens.append(MechanicToken(213, resource=int(Resource.DIE_ROLL),
                                    amount=math.log1p(effect.amount),
                                    probability=0.5))
    if effect.type == EffectType.ROLL_EVENT_DIE_FACE:
        tokens.append(MechanicToken(221, resource=int(Resource.DIE_ROLL),
                                    amount=math.log1p(effect.amount),
                                    probability=1 / effect.amount))
    if effect.type == EffectType.GAIN_SECOND_ROTATING_CURSE_REMOVE_FIRST:
        tokens.append(MechanicToken(224,
                                    resource=int(Resource.CURSE_REWARD_CARDS),
                                    card_kind=int(CardKind.CURSE),
                                    amount=math.log1p(2)))
    if effect.required_event_die_success is not None:
        tokens.append(MechanicToken(214 if effect.required_event_die_success else 215,
                                    resource=int(Resource.DIE_ROLL)))
    if effect.skip_if_potion_obtain_prevented:
        tokens.append(MechanicToken(219,
                                    trigger=int(Trigger.POTION_OBTAIN_ATTEMPT),
                                    resource=int(Resource.OWNED_POTIONS)))
    tokens.extend(MechanicToken(209, resource=int(Resource.MASTER_DECK_CARDS),
                                card_rarity=int(rarity))
                  for rarity in effect.allowed_card_rarities)
    if effect.include_purgeable_curses:
        tokens.append(MechanicToken(235,
                                    effect_type=int(EffectType.TRANSFORM_MASTER_DECK_CARDS),
                                    resource=int(Resource.MASTER_DECK_CARDS),
                                    card_kind=int(CardKind.CURSE)))
    if effect.type in (EffectType.TAKE_NORMAL_DAMAGE,
                       EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP):
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    damage_kind=int(DamageKind.NORMAL),
                                    resource=int(Resource.PLAYER_BLOCK),
                                    amount=(math.log1p(1 / effect.amount)
                                            if effect.type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP
                                            else math.log1p(effect.amount))))
    if effect.type == EffectType.TAKE_NORMAL_DAMAGE_PER_MAX_HP:
        tokens.append(MechanicToken(197, effect_type=int(effect.type),
                                    resource=int(Resource.PLAYER_MAX_HP),
                                    amount=math.log1p(1 / effect.amount)))
    if effect.type == EffectType.HEAL_TO_MAX_HP:
        tokens.append(MechanicToken(201, effect_type=int(effect.type),
                                    resource=int(Resource.PLAYER_MAX_HP)))
    if effect.type == EffectType.EXCHANGE_RELIC_FOR_GOLD:
        tokens.extend((
            MechanicToken(203, effect_type=int(effect.type),
                          resource=int(Resource.PLAYER_GOLD)),
            MechanicToken(204, effect_type=int(effect.type),
                          resource=int(Resource.RELIC_TRADE_VALUE)),
        ))
    if effect.zero_hit_attack_status:
        tokens.extend((
            MechanicToken(184, damage_kind=int(DamageKind.ZERO_HIT_STATUS_ONLY),
                          resource=int(Resource.PLAYER_WEAK),
                          trigger=int(Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED)),
            MechanicToken(184, damage_kind=int(DamageKind.ZERO_HIT_STATUS_ONLY),
                          resource=int(Resource.ENEMY_VULNERABLE),
                          trigger=int(Trigger.ENEMY_NORMAL_DAMAGE_RECEIVED)),
        ))
    if effect.required_living_enemy_index is not None:
        tokens.append(MechanicToken(182, resource=int(Resource.LIVING_ENEMIES),
                                    amount=math.log1p(effect.required_living_enemy_index + 1)))
    if effect.type == EffectType.CLEAR_ALL_ENEMY_POWERS:
        tokens.extend(MechanicToken(179, effect_type=int(effect.type),
                                    resource=int(resource)) for resource in (
                                        Resource.ENEMY_STRENGTH,
                                        Resource.ENEMY_WEAK,
                                        Resource.ENEMY_VULNERABLE,
                                        Resource.ENEMY_POISON))
    if effect.type == EffectType.OFFER_COURIER_PURCHASE:
        tokens.extend((
            MechanicToken(5, effect_type=int(effect.type),
                          target=int(effect.target), resource=int(Resource.OWNED_POTIONS)),
            MechanicToken(5, effect_type=int(effect.type),
                          target=int(effect.target), resource=int(Resource.OWNED_RELICS)),
            MechanicToken(273, target=int(effect.target),
                          resource=int(Resource.RELIC_REWARD_DECK)),
        ))
    if effect.type in (EffectType.GAIN_RANDOM_RELIC,
                       EffectType.GAIN_RANDOM_RELIC_REWARDS):
        tokens.append(MechanicToken(273, target=int(effect.target),
                                    resource=int(Resource.RELIC_REWARD_DECK),
                                    amount=math.log1p(effect.amount)))
    if effect.type == EffectType.GAIN_RANDOM_BOSS_RELIC:
        tokens.append(MechanicToken(273, target=int(effect.target),
                                    resource=int(Resource.BOSS_RELIC_REWARD_DECK),
                                    amount=math.log1p(effect.amount)))
    if effect.type == EffectType.GAIN_RANDOM_COLORLESS_CARDS:
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.MASTER_DECK_CARDS)))
    if effect.type == EffectType.GAIN_DUPLICATE_RANDOM_CARD:
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.MASTER_DECK_CARDS)))
    if effect.type in (EffectType.OFFER_RARE_CARD_CHOICE,
                       EffectType.GAIN_RANDOM_RARE_CARDS,
                       EffectType.OFFER_NORMAL_CARD_PACKS,
                       EffectType.OFFER_NORMAL_CARD_CHOICE,
                       EffectType.GAIN_RANDOM_NORMAL_CARDS):
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.MASTER_DECK_CARDS)))
    if effect.must_choose:
        tokens.append(MechanicToken(310, effect_type=int(effect.type),
                                    resource=int(Resource.MASTER_DECK_CARDS)))
    if effect.type in (EffectType.TRANSFORM_MASTER_DECK_CARDS,
                       EffectType.TRANSFORM_RANDOM_MASTER_DECK_CARDS):
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.NORMAL_REWARD_CARDS)))
    if effect.type == EffectType.PLAY_COPY_LAST_CARD_AT_X_COST:
        tokens.append(MechanicToken(5, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.ENERGY)))
    if effect.type == EffectType.PROC_POISON:
        tokens.append(MechanicToken(125, effect_type=int(EffectType.LOSE_HP),
                                    target=int(Target.ENEMY),
                                    resource=int(Resource.ENEMY_POISON)))
    if effect.ignore_strength_cap:
        tokens.append(MechanicToken(
            123, target=int(effect.target),
            resource=int(Resource.ENEMY_STRENGTH if effect.target == Target.ENEMY
                         else Resource.PLAYER_STRENGTH)))
    if effect.type in (EffectType.APPLY_POISON, EffectType.MULTIPLY_POISON):
        tokens.append(MechanicToken(117, effect_type=int(EffectType.LOSE_HP),
                                    target=int(Target.ENEMY),
                                    trigger=int(Trigger.END_TURN_BEFORE_CARDS),
                                    resource=int(Resource.ENEMY_POISON),
                                    amount=math.log1p(1)))
        tokens.append(MechanicToken(118, resource=int(Resource.ENEMY_POISON),
                                    amount=math.log1p(30)))
    if effect.type == EffectType.SCRY:
        tokens.append(MechanicToken(87, effect_type=int(EffectType.SCRY),
                                    resource=int(Resource.DRAW_PILE_CARDS),
                                    amount=math.log1p(effect.amount)))
        tokens.append(MechanicToken(88, effect_type=int(EffectType.SCRY),
                                    resource=int(Resource.DISCARD_PILE_CARDS)))
    if effect.type == EffectType.DISCARD_NON_RETAIN_HAND:
        tokens.append(MechanicToken(92, resource=int(Resource.HAND_CARDS)))
        tokens.append(MechanicToken(93, resource=int(Resource.DISCARD_PILE_CARDS)))
    if effect.type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN:
        tokens.append(MechanicToken(94, resource=int(Resource.DISCARD_PILE_CARDS),
                                    amount=math.log1p(effect.amount)))
        tokens.append(MechanicToken(95, resource=int(Resource.HAND_CARDS)))
        tokens.append(MechanicToken(8, trigger=int(Trigger.END_TURN)))
    if effect.type == EffectType.DRAW_AND_QUEUE_PLAY:
        tokens.append(MechanicToken(98, resource=int(Resource.DRAW_PILE_CARDS),
                                    amount=math.log1p(effect.amount)))
        tokens.append(MechanicToken(99, resource=int(Resource.HAND_CARDS)))
        tokens.append(MechanicToken(100, resource=int(Resource.ENERGY)))
        if effect.exhaust_queued_played:
            tokens.append(MechanicToken(101, resource=int(Resource.EXHAUST_PILE_CARDS)))
        if effect.sequential_queued_play:
            tokens.append(MechanicToken(102, resource=int(Resource.DRAW_PILE_CARDS)))
    if effect.requires_stance is not None:
        tokens.append(MechanicToken(72, resource=int(Resource.PLAYER_STANCE),
                                    stance=int(effect.requires_stance)))
    if effect.excludes_stance is not None:
        tokens.append(MechanicToken(76, resource=int(Resource.PLAYER_STANCE),
                                    stance=int(effect.excludes_stance)))
    if effect.requires_stance_changed_this_turn:
        tokens.append(MechanicToken(77, resource=int(Resource.STANCE_CHANGED_THIS_TURN),
                                    trigger=int(Trigger.TURN_START)))
    if effect.bonus_if_retained_last_turn:
        tokens.append(MechanicToken(78, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(effect.target),
                                    trigger=int(Trigger.END_TURN),
                                    resource=int(Resource.HAND_CARDS),
                                    amount=math.log1p(effect.bonus_if_retained_last_turn)))
    if effect.bonus_per_retain_in_hand:
        tokens.append(MechanicToken(82, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(effect.target),
                                    resource=int(Resource.HAND_CARDS),
                                    amount=math.log1p(effect.bonus_per_retain_in_hand)))
    if effect.scaling_resource is not None:
        tokens.append(MechanicToken(85, effect_type=int(EffectType.DEAL_DAMAGE),
                                    target=int(effect.target),
                                    resource=int(effect.scaling_resource),
                                    amount=math.log1p(effect.bonus_per_resource_unit)))
    if effect.x_amount_per_energy:
        tokens.append(MechanicToken(85, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.ENERGY),
                                    amount=math.log1p(effect.x_amount_per_energy)))
    if effect.repeat_resource is not None:
        tokens.append(MechanicToken(86, effect_type=int(EffectType.DEAL_DAMAGE
                                                      if effect.type == EffectType.DEAL_DAMAGE_PER_RESOURCE
                                                      else EffectType.GAIN_BLOCK),
                                    target=int(effect.target),
                                    resource=int(effect.repeat_resource),
                                    amount=math.log1p(1)))
    if effect.x_repeat_per_energy:
        tokens.append(MechanicToken(86, effect_type=int(effect.type),
                                    target=int(effect.target),
                                    resource=int(Resource.ENERGY),
                                    amount=math.log1p(effect.x_repeat_per_energy)))
    if effect.type == EffectType.CHANGE_STANCE:
        assert effect.stance is not None
        rules = STANCE_RULES[effect.stance]
        if rules.normal_attack_damage_bonus:
            tokens.append(MechanicToken(73, effect_type=int(EffectType.DEAL_DAMAGE),
                                        target=int(Target.ENEMY), stance=int(effect.stance),
                                        amount=math.log1p(rules.normal_attack_damage_bonus)))
        if rules.end_turn_self_damage:
            tokens.append(MechanicToken(74, effect_type=int(EffectType.DEAL_DAMAGE),
                                        target=int(Target.PLAYER), trigger=int(Trigger.END_TURN),
                                        stance=int(effect.stance),
                                        amount=math.log1p(rules.end_turn_self_damage)))
        if rules.exit_energy:
            tokens.append(MechanicToken(75, effect_type=int(EffectType.GAIN_ENERGY),
                                        target=int(Target.SELF), resource=int(Resource.ENERGY),
                                        stance=int(effect.stance),
                                        amount=math.log1p(rules.exit_energy)))
    if effect.gain_block_equal_enemy_hp_lost:
        tokens.append(MechanicToken(71, target=int(Target.SELF),
                                    resource=int(Resource.PLAYER_BLOCK)))
    if effect.requires_previous_damage_kill:
        tokens.append(MechanicToken(64, resource=int(Resource.ENEMY_HP)))
    if effect.excludes_minion:
        tokens.append(MechanicToken(65, target=int(Target.ENEMY)))
    if effect.type == EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY:
        tokens.append(MechanicToken(56, resource=int(Resource.CARD_COST),
                                    amount=math.log1p(1)))
        tokens.append(MechanicToken(57, resource=int(Resource.ENERGY),
                                    amount=math.log1p(2)))
    if effect.type == EffectType.MOVE_TOP_DISCARD_IF_COST_TO_HAND:
        tokens.append(MechanicToken(56,
                                    resource=int(Resource.PRINTED_CARD_COST),
                                    amount=math.log1p(effect.amount)))
    if effect.type == EffectType.GAIN_BLOCK_IF_LAST_DISCARD_COST_ZERO:
        tokens.append(MechanicToken(56,
                                    resource=int(Resource.PRINTED_CARD_COST)))
    if effect.type == EffectType.MOVE_CHOSEN_HAND_TO_DRAW_TOP:
        tokens.append(MechanicToken(47, resource=int(Resource.DRAW_PILE_CARDS)))
    if effect.requires_nonempty_hand_before_effects:
        tokens.append(MechanicToken(48, resource=int(Resource.HAND_CARDS),
                                    amount=math.log1p(1)))
    if effect.type == EffectType.SEARCH_DRAW_TO_HAND:
        tokens.append(MechanicToken(49, resource=int(Resource.HAND_CARDS)))
    if effect.type == EffectType.SEARCH_DRAW_TO_PLAY_TWICE:
        tokens.append(MechanicToken(138, resource=int(Resource.DRAW_PILE_CARDS)))
        tokens.append(MechanicToken(139, card_kind=int(CardKind.ATTACK)))
        tokens.append(MechanicToken(139, card_kind=int(CardKind.SKILL)))
        tokens.append(MechanicToken(140, resource=int(Resource.ENERGY),
                                    amount=math.log1p(2)))
        tokens.append(MechanicToken(141, resource=int(Resource.EXHAUST_PILE_CARDS)))
    if effect.type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND:
        tokens.append(MechanicToken(51, resource=int(Resource.HAND_CARDS)))
    if effect.type == EffectType.DRAW_THEN_DISCARD_CHOICE:
        tokens.append(MechanicToken(42, amount=math.log1p(effect.amount),
                                    resource=int(Resource.HAND_CARDS)))
        tokens.append(_effect_token(Effect(EffectType.DRAW_CARDS, 1, Target.SELF)))
        tokens.append(_effect_token(Effect(EffectType.DISCARD_CHOSEN_HAND, 1, Target.SELF)))
    if effect.bonus_per_enemy_weak:
        tokens.append(MechanicToken(39, resource=int(Resource.ENEMY_WEAK),
                                    amount=math.log1p(effect.bonus_per_enemy_weak)))
    if effect.bonus_per_enemy_poison:
        tokens.append(MechanicToken(39, resource=int(Resource.ENEMY_POISON),
                                    amount=math.log1p(effect.bonus_per_enemy_poison)))
    if effect.per_hand_discard:
        tokens.append(MechanicToken(38, resource=int(Resource.HAND_CARDS_DISCARDED),
                                    amount=math.log1p(effect.per_hand_discard)))
    if effect.card is not None:
        tokens.append(MechanicToken(12))
        tokens.extend(_card_tokens(effect.card, include_generated=False))
    if effect.relic is not None:
        tokens.append(MechanicToken(194, resource=int(Resource.OWNED_RELICS)))
        tokens.extend(mechanic_tokens(effect.relic))
    if effect.enemy is not None:
        if effect.max_living_summons is not None:
            tokens.append(MechanicToken(167, resource=int(Resource.LIVING_ENEMIES),
                                        amount=math.log1p(effect.max_living_summons)))
        if effect.hidden_summoned_enemy:
            tokens.append(MechanicToken(298, resource=int(Resource.LIVING_ENEMIES)))
        else:
            tokens.extend(mechanic_tokens(effect.enemy))
    if effect.enemy_options:
        if effect.max_living_summons is not None:
            tokens.append(MechanicToken(167, resource=int(Resource.LIVING_ENEMIES),
                                        amount=math.log1p(effect.max_living_summons)))
        tokens.append(MechanicToken(168, resource=int(Resource.LIVING_ENEMIES),
                                    amount=math.log1p(len(effect.enemy_options)),
                                    probability=1.0 if effect.summon_pool else 0.0))
        if effect.summon_slot_group is not None:
            tokens.append(MechanicToken(170, resource=int(Resource.LIVING_ENEMIES),
                                        amount=math.log1p(effect.amount)))
        if effect.hidden_summoned_enemy:
            tokens.append(MechanicToken(298, resource=int(Resource.LIVING_ENEMIES)))
        else:
            for option in effect.enemy_options:
                tokens.extend(mechanic_tokens(option))
    if effect.requires_enemy_attacking:
        tokens.append(MechanicToken(171, resource=int(Resource.ENEMIES_ATTACKING)))
    if effect.options:
        tokens.append(MechanicToken(115, amount=math.log1p(len(effect.options))))
        for option in effect.options:
            tokens.append(MechanicToken(116))
            tokens.extend(_card_tokens(option, include_generated=False))
    if effect.orb is not None:
        tokens.append(MechanicToken(17))
        tokens.extend(_orb_tokens(effect.orb))
    if effect.power is not None:
        tokens.append(MechanicToken(18))
        tokens.extend(_power_tokens(effect.power))
    if effect.per_orb_effects:
        tokens.append(MechanicToken(20))
        for nested in effect.per_orb_effects:
            tokens.extend(_nested_effect_tokens(nested))
    if effect.on_summon_effects:
        tokens.append(MechanicToken(297, effect_type=int(EffectType.SUMMON_ENEMY),
                                    target=int(Target.ENEMY)))
        for nested in effect.on_summon_effects:
            tokens.extend(_nested_effect_tokens(nested))
    return tuple(tokens)


def _card_tokens(card: CardDefinition, include_generated: bool = True) -> tuple[MechanicToken, ...]:
    tokens = [MechanicToken(1), MechanicToken(2, entity_type=1,
                                              card_kind=int(card.kind or 0),
                                              card_rarity=int(card.rarity or 0)),
              MechanicToken(24 if card.cost == -1 else 3,
                            amount=math.log1p(card.min_x_energy if card.cost == -1 else card.cost),
                            resource=int(Resource.ENERGY))]
    for effect in card.effects:
        tokens.extend(_nested_effect_tokens(effect) if include_generated else (_effect_token(effect),))
        if effect.reuse_previous_row_target:
            tokens.append(MechanicToken(314, target=int(Target.CHOSEN_ENEMY_ROW),
                                        resource=int(Resource.ENEMY_ROW)))
    for effect in card.effects:
        if effect.type == EffectType.GAIN_BLOCK and effect.target in (Target.SELF, Target.PLAYER, Target.ANY_PLAYER):
            tokens.append(MechanicToken(120 if effect.ignore_card_dexterity else 119,
                                        resource=int(Resource.PLAYER_DEXTERITY),
                                        target=int(effect.target), amount=math.log1p(1)))
    if card.end_turn_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.END_TURN), probability=1.0))
        tokens.extend(_effect_token(effect) for effect in card.end_turn_effects)
    if card.on_draw_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.CARD_DRAW), probability=1.0))
        for effect in card.on_draw_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if card.on_exhaust_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.CARD_EXHAUST), probability=1.0))
        for effect in card.on_exhaust_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if card.on_manual_discard_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.MANUAL_DISCARD), probability=1.0))
        for effect in card.on_manual_discard_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if card.on_scry_discard_effects:
        tokens.append(MechanicToken(4, trigger=int(Trigger.SCRY_DISCARD), probability=1.0))
        for effect in card.on_scry_discard_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if card.on_master_deck_remove_effects:
        tokens.append(MechanicToken(145, trigger=int(Trigger.MASTER_DECK_CARD_REMOVED),
                                    resource=int(Resource.MASTER_DECK_CARDS)))
        for effect in card.on_master_deck_remove_effects:
            tokens.extend(_nested_effect_tokens(effect))
    if not card.purgeable:
        tokens.append(MechanicToken(153, resource=int(Resource.MASTER_DECK_CARDS)))
    if card.exhaust:
        tokens.append(MechanicToken(7))
    if not card.recoverable_from_exhaust:
        tokens.append(MechanicToken(50, resource=int(Resource.EXHAUST_PILE_CARDS)))
    if card.retain:
        tokens.append(MechanicToken(8))
    if card.cost_if_player_lost_hp is not None:
        tokens.append(MechanicToken(41, resource=int(Resource.PLAYER_HP_LOST_THIS_COMBAT),
                                    amount=math.log1p(card.cost_if_player_lost_hp)))
    if card.cost_reduction_per_power_played:
        tokens.append(MechanicToken(55,
                                    resource=int(Resource.POWERS_PLAYED_THIS_COMBAT),
                                    amount=math.log1p(card.cost_reduction_per_power_played)))
    if card.cost_reduction_per_power_in_play:
        tokens.append(MechanicToken(55,
                                    resource=int(Resource.PLAYER_POWERS_IN_PLAY),
                                    amount=math.log1p(card.cost_reduction_per_power_in_play)))
    if card.rebound:
        tokens.append(MechanicToken(26))
    if card.attack_only_hand:
        tokens.append(MechanicToken(27))
    if card.requires_no_other_attacks:
        tokens.append(MechanicToken(79, resource=int(Resource.HAND_CARDS),
                                    card_kind=int(CardKind.ATTACK)))
    if card.requires_empty_draw_pile:
        tokens.append(MechanicToken(36, resource=int(Resource.DRAW_PILE_CARDS)))
    if card.ethereal:
        tokens.append(MechanicToken(9))
    if not card.playable:
        tokens.append(MechanicToken(10))
    if card.option_damage_uses_attack_modifiers:
        tokens.append(MechanicToken(121, resource=int(Resource.PLAYER_STRENGTH),
                                    card_kind=int(CardKind.ATTACK)))
    if not card.copyable:
        tokens.append(MechanicToken(32))
    if card.copyable_by_history:
        tokens.append(MechanicToken(311))
    if not card.replayable:
        tokens.append(MechanicToken(294))
    if card.blocked_by_power is not None:
        tokens.append(MechanicToken(33))
        tokens.extend(_power_tokens(card.blocked_by_power))
    if card.purge_on_exhaust:
        tokens.append(MechanicToken(11))
    if card.power:
        tokens.append(MechanicToken(13))
    if card.strike:
        tokens.append(MechanicToken(15))
    tokens.extend(MechanicToken(16, card_tag=int(tag)) for tag in card.tags)
    return tuple(tokens)


def mechanic_tokens(entity: Entity) -> tuple[MechanicToken, ...]:
    """No display key or entity ID enters the representation."""
    if isinstance(entity, CardRewardSource):
        return (MechanicToken(1), MechanicToken(
            293, entity_type=9,
            resource=int(Resource.COLORLESS_REWARD_CARDS
                         if entity.character is None else Resource.RARE_REWARD_CARDS
                         if entity.rare else Resource.NORMAL_REWARD_CARDS),
            reward_character=int(entity.character or 0)))
    if isinstance(entity, CombatCardRewardRule):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=7)]
        tokens.extend(MechanicToken(
            288, room_kind=int(room_kind), trigger=int(Trigger.COMBAT_REWARD))
            for room_kind in entity.room_kinds)
        tokens.extend(_nested_effect_tokens(entity.effect))
        return tuple(tokens)
    if isinstance(entity, ActCardRewardShuffle):
        tokens = [MechanicToken(1), MechanicToken(
            284, entity_type=13, resource=int(Resource.NORMAL_REWARD_CARDS))]
        tokens.extend(MechanicToken(
            285, resource=int(Resource.RUN_REGION),
            amount=math.log1p(int(region))) for region in entity.destinations)
        if entity.includes_skipped_cards:
            tokens.append(MechanicToken(
                286, resource=int(Resource.NORMAL_REWARD_CARDS)))
        return tuple(tokens)
    if isinstance(entity, DoubleBossRule):
        tokens = [MechanicToken(1),
                  MechanicToken(280, resource=int(Resource.ASCENSION_LEVEL),
                                amount=math.log1p(entity.minimum_ascension)),
                  MechanicToken(281, resource=int(Resource.RUN_REGION),
                                amount=math.log1p(int(entity.region))),
                  MechanicToken(282, resource=int(Resource.BOSS_ENCOUNTER_DECK),
                                amount=math.log1p(entity.bosses_required))]
        if entity.different_bosses:
            tokens.append(MechanicToken(283,
                                        resource=int(Resource.BOSS_ENCOUNTER_DECK)))
        return tuple(tokens)
    if isinstance(entity, AscensionStartingCard):
        return (MechanicToken(1),
                MechanicToken(261, resource=int(Resource.MASTER_DECK_CARDS),
                              amount=math.log1p(entity.minimum_ascension)),
                *mechanic_tokens(entity.card))
    if isinstance(entity, AscensionMaxHpLoss):
        return (MechanicToken(1),
                MechanicToken(262, resource=int(Resource.PLAYER_MAX_HP),
                              amount=math.log1p(entity.minimum_ascension)),
                MechanicToken(263, resource=int(Resource.PLAYER_MAX_HP),
                              amount=math.log1p(entity.amount)))
    if isinstance(entity, AscensionStartingHpBelowMax):
        return (MechanicToken(1),
                MechanicToken(264, resource=int(Resource.PLAYER_HP),
                              amount=math.log1p(entity.minimum_ascension)),
                MechanicToken(265, resource=int(Resource.PLAYER_MAX_HP),
                              amount=math.log1p(entity.amount)))
    if isinstance(entity, AscensionTransitionHeal):
        return (MechanicToken(1),
                MechanicToken(266, resource=int(Resource.PLAYER_HP),
                              amount=math.log1p(entity.minimum_ascension)),
                MechanicToken(267),
                *_nested_effect_tokens(entity.below_threshold),
                MechanicToken(268),
                *_nested_effect_tokens(entity.at_or_above_threshold))
    if isinstance(entity, ActFourGate):
        return (MechanicToken(1),
                MechanicToken(259, entity_type=13,
                              resource=int(Resource.RUN_REGION),
                              amount=math.log1p(int(entity.destination))),
                *(MechanicToken(260, act_key=int(key),
                                resource=int(Resource.ACT_KEYS),
                                amount=math.log1p(1))
                  for key in sorted(entity.required_keys)))
    if isinstance(entity, SapphireKeyChoice):
        return (MechanicToken(1),
                MechanicToken(257, entity_type=12,
                              room_kind=int(entity.room_kind),
                              resource=int(Resource.RUN_ROOM)),
                MechanicToken(258, resource=int(Resource.SHOP_RELIC_OFFERS
                                                if entity.room_kind == RoomKind.SHOP
                                                else Resource.RELIC_REWARD_OPTIONS),
                              amount=math.log1p(1)),
                *_nested_effect_tokens(entity.reward))
    if isinstance(entity, CampfireRecall):
        return (MechanicToken(1),
                MechanicToken(255, entity_type=11,
                              resource=int(Resource.RUN_ROOM),
                              room_kind=int(RoomKind.CAMPFIRE)),
                MechanicToken(256, resource=int(Resource.CAMPFIRE_ACTIONS),
                              amount=math.log1p(1)),
                *_nested_effect_tokens(entity.reward))
    if isinstance(entity, MapRoom):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=10,
                                                room_kind=int(entity.kind)),
                  MechanicToken(253, resource=int(Resource.MAP_PATHS),
                                amount=math.log1p(entity.row))]
        if entity.burning_elite:
            tokens.append(MechanicToken(252, act_key=int(ActKey.EMERALD),
                                        resource=int(Resource.DRAW_PILE_CARDS),
                                        amount=math.log1p(2)))
            tokens.extend(_nested_effect_tokens(BURNING_ELITE_EFFECT))
            tokens.append(MechanicToken(254, act_key=int(ActKey.EMERALD),
                                        resource=int(Resource.ACT_KEYS),
                                        trigger=int(Trigger.COMBAT_REWARD),
                                        amount=math.log1p(1)))
            tokens.extend(_nested_effect_tokens(EMERALD_KEY_REWARD_EFFECT))
        return tuple(tokens)
    if isinstance(entity, MapRoomObservation):
        if entity.kind is None:
            return (MechanicToken(1), MechanicToken(
                290, entity_type=10, resource=int(Resource.MAP_PATHS),
                amount=math.log1p(entity.row)))
        return mechanic_tokens(MapRoom(entity.key, entity.row, entity.kind,
                                       burning_elite=bool(entity.burning_elite)))
    if isinstance(entity, NeowDailySealedDeck):
        return (MechanicToken(1),
                MechanicToken(270, entity_type=9,
                              resource=int(Resource.NORMAL_REWARD_CARDS),
                              amount=math.log1p(entity.offer_count)),
                MechanicToken(271, entity_type=9,
                              resource=int(Resource.RARE_REWARD_CARDS)),
                MechanicToken(272, entity_type=9,
                              resource=int(Resource.MASTER_DECK_CARDS),
                              amount=math.log1p(entity.choose_count)))
    if isinstance(entity, DailyModifierDefinition):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=9)]
        for effect in entity.starting_effects:
            tokens.extend(_nested_effect_tokens(effect))
            if effect.relic is not None:
                tokens.extend(mechanic_tokens(effect.relic)[1:])
        if entity.distinct_normal_reward_sources:
            tokens.append(MechanicToken(
                291, resource=int(Resource.NORMAL_REWARD_CARDS),
                amount=math.log1p(entity.distinct_normal_reward_sources)))
            tokens.append(MechanicToken(
                291, resource=int(Resource.COLORLESS_REWARD_CARDS),
                amount=math.log1p(entity.distinct_normal_reward_sources)))
        if entity.distinct_rare_reward_sources:
            tokens.append(MechanicToken(
                292, resource=int(Resource.RARE_REWARD_CARDS),
                amount=math.log1p(entity.distinct_rare_reward_sources)))
        if entity.conceals_map_tokens:
            tokens.append(MechanicToken(290, resource=int(Resource.MAP_PATHS)))
        if entity.encounter_card_reward_replacement is not None:
            tokens.append(MechanicToken(
                289, effect_type=int(EffectType.OFFER_NORMAL_CARD_PACKS),
                room_kind=int(RoomKind.COMBAT),
                resource=int(Resource.NORMAL_REWARD_CARDS)))
            tokens.extend(_nested_effect_tokens(
                entity.encounter_card_reward_replacement))
        if entity.normal_card_reward_replacement is not None:
            tokens.append(MechanicToken(
                287, effect_type=int(EffectType.OFFER_NORMAL_CARD_PACKS),
                resource=int(Resource.NORMAL_REWARD_CARDS)))
            tokens.extend(_nested_effect_tokens(
                entity.normal_card_reward_replacement))
        if entity.prevents_campfire_rest:
            tokens.append(MechanicToken(150, trigger=int(Trigger.CAMPFIRE_REST),
                                        resource=int(Resource.PLAYER_HP)))
        for triggered in entity.triggered_effects:
            tokens.append(MechanicToken(4, trigger=int(triggered.trigger),
                                        probability=triggered.probability))
            if triggered.requires_character is not None:
                tokens.append(MechanicToken(312, required_character=int(triggered.requires_character)))
            for effect in triggered.effects:
                tokens.extend(_nested_effect_tokens(effect))
        return tuple(tokens)
    if isinstance(entity, NeowDailyBlessing):
        tokens = [MechanicToken(1), MechanicToken(250, entity_type=9,
                                                resource=int(Resource.RUN_ROOM),
                                                room_kind=int(RoomKind.EVENT))]
        if DailyModifier.HEIRLOOM in entity.modifiers:
            tokens.append(MechanicToken(251,
                                        resource=int(Resource.OWNED_RELICS)))
        if DailyModifier.ALLSTAR in entity.modifiers:
            tokens.append(MechanicToken(251,
                                        resource=int(Resource.COLORLESS_REWARD_CARDS)))
        if DailyModifier.SHINY in entity.modifiers:
            tokens.append(MechanicToken(251,
                                        resource=int(Resource.RARE_REWARD_CARDS)))
        if DailyModifier.CURSED in entity.modifiers:
            tokens.append(MechanicToken(251,
                                        resource=int(Resource.CURSE_REWARD_CARDS)))
        if DailyModifier.SPECIALIZED in entity.modifiers:
            tokens.append(MechanicToken(251,
                                        resource=int(Resource.CARD_LIBRARY)))
            tokens.append(MechanicToken(269,
                                        resource=int(Resource.CARD_LIBRARY),
                                        amount=math.log1p(1)))
        for effect in entity.effects:
            tokens.extend(_nested_effect_tokens(effect))
        if DailyModifier.SEALED_DECK in entity.modifiers:
            tokens.extend(mechanic_tokens(NeowDailySealedDeck())[1:])
        return tuple(tokens)
    if isinstance(entity, NeowOption):
        tokens = [MechanicToken(1), MechanicToken(231, entity_type=9)]
        delayed_curse = (entity.drawback is not None
                         and entity.drawback.type == EffectType.DRAW_ROTATING_CURSE)
        if entity.drawback is not None and not delayed_curse:
            tokens.append(MechanicToken(232))
            tokens.extend(_nested_effect_tokens(entity.drawback))
        tokens.append(MechanicToken(233))
        for effect in entity.rewards:
            tokens.extend(_nested_effect_tokens(effect))
        if delayed_curse:
            assert entity.drawback is not None
            tokens.append(MechanicToken(232))
            tokens.extend(_nested_effect_tokens(entity.drawback))
            tokens.extend(_nested_effect_tokens(Effect(
                EffectType.OBTAIN_PENDING_CURSE, 1, Target.SELF)))
        return tuple(tokens)
    if isinstance(entity, NeowQuickStartOpening):
        return (MechanicToken(1),
                MechanicToken(234, entity_type=9,
                              amount=math.log1p(int(entity.target_region))),
                *(token for effect in entity.effects
                  for token in _nested_effect_tokens(effect)))
    if isinstance(entity, NeowQuickStartTransform):
        return (MechanicToken(1), MechanicToken(236, entity_type=9),
                MechanicToken(237, resource=int(Resource.MASTER_DECK_CARDS)),
                *_nested_effect_tokens(entity.effect))
    if isinstance(entity, NeowQuickStartDieFace):
        tokens = [MechanicToken(1), MechanicToken(238, entity_type=9,
                                resource=int(Resource.DIE_ROLL),
                                amount=math.log1p(entity.face),
                                probability=1 / 6)]
        if entity.optional:
            tokens.append(MechanicToken(239))
        for effect in entity.effects:
            tokens.extend(_nested_effect_tokens(effect))
        return tuple(tokens)
    if isinstance(entity, NeowQuickStartPotion):
        return (MechanicToken(1), MechanicToken(240, entity_type=9),
                *_nested_effect_tokens(entity.effect))
    if isinstance(entity, NeowQuickStartRelics):
        return (MechanicToken(1),
                MechanicToken(241, entity_type=9,
                              resource=int(Resource.OWNED_RELICS),
                              amount=math.log1p(entity.count)),
                *_nested_effect_tokens(entity.effect))
    if isinstance(entity, NeowQuickStartBossChest):
        tokens = [MechanicToken(1),
                  MechanicToken(275, entity_type=9,
                                resource=int(Resource.BOSS_RELIC_REWARD_DECK),
                                amount=math.log1p(entity.options_per_round)),
                  MechanicToken(276, resource=int(Resource.OWNED_RELICS),
                                amount=math.log1p(entity.claims_per_round)),
                  MechanicToken(277, resource=int(Resource.RUN_REGION),
                                amount=math.log1p(int(entity.target_region))),
                  MechanicToken(278, resource=int(Resource.RELIC_REWARD_OPTIONS),
                                amount=math.log1p(entity.rounds))]
        if entity.can_skip:
            tokens.append(MechanicToken(279,
                                        resource=int(Resource.RELIC_REWARD_OPTIONS)))
        return tuple(tokens)
    if isinstance(entity, NeowQuickStartRareCards):
        return (MechanicToken(1),
                MechanicToken(242, entity_type=9,
                              resource=int(Resource.RARE_REWARD_CARDS),
                              amount=math.log1p(entity.rounds)),
                *_nested_effect_tokens(entity.effect))
    if isinstance(entity, NeowQuickStartLaterCards):
        return (MechanicToken(1),
                MechanicToken(243, entity_type=9,
                              resource=int(Resource.NORMAL_REWARD_CARDS),
                              amount=math.log1p(entity.count)),
                *(_nested_effect_tokens(entity.effect)
                  if entity.effect is not None else ()))
    if isinstance(entity, NeowQuickStartRemoval):
        return (MechanicToken(1), MechanicToken(244, entity_type=9),
                *(MechanicToken(245,
                                resource=int(Resource.MASTER_DECK_CARDS),
                                amount=math.log1p(count))
                  for count in entity.choices),
                *(token for effect in entity.effects
                  for token in _nested_effect_tokens(effect)))
    if isinstance(entity, NeowQuickStartUpgrades):
        return (MechanicToken(1), MechanicToken(246, entity_type=9),
                *_nested_effect_tokens(entity.effect))
    if isinstance(entity, NeowQuickStartMerchant):
        return (MechanicToken(1),
                MechanicToken(247, entity_type=9,
                              room_kind=int(entity.room_kind),
                              resource=int(Resource.RUN_ROOM)))
    if isinstance(entity, NeowQuickStartDestination):
        return (MechanicToken(1),
                MechanicToken(248, entity_type=9,
                              resource=int(Resource.RUN_REGION),
                              amount=math.log1p(int(entity.target_region))),
                *(MechanicToken(249, resource=int(Resource.ACT_KEYS),
                                act_key=int(key), amount=math.log1p(1))
                  for key in sorted(entity.granted_keys)))
    if isinstance(entity, EventDefinition):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=9,
                                room_kind=int(RoomKind.EVENT))]
        stage_ids = {stage: index + 1 for index, stage in enumerate(
            dict.fromkeys(option.stage for option in entity.options))}
        if entity.reveal_master_deck_cards:
            tokens.append(MechanicToken(198,
                                        resource=int(Resource.MASTER_DECK_CARDS),
                                        amount=math.log1p(entity.reveal_master_deck_cards)))
        if entity.reveal_payable_relic:
            tokens.append(MechanicToken(206,
                                        resource=int(Resource.OWNED_RELICS),
                                        amount=math.log1p(1)))
        if entity.select_hidden_payable_relic:
            tokens.append(MechanicToken(208,
                                        resource=int(Resource.OWNED_RELICS),
                                        amount=math.log1p(1)))
        if entity.locks_relic_activation:
            tokens.append(MechanicToken(210,
                                        resource=int(Resource.OWNED_RELICS)))
        if entity.first_exordium_floor_skip:
            tokens.append(MechanicToken(226, room_kind=int(RoomKind.EVENT),
                                        amount=math.log1p(2)))
            if entity.first_exordium_skip_option is not None:
                tokens.append(MechanicToken(318, room_kind=int(RoomKind.EVENT)))
            if entity.first_exordium_skip_refund_relic is not None:
                tokens.append(MechanicToken(227, resource=int(Resource.PLAYER_GOLD),
                                            amount=math.log1p(entity.first_exordium_skip_refund_gold)))
                tokens.extend(mechanic_tokens(entity.first_exordium_skip_refund_relic))
            if entity.first_exordium_skip_marker is not None:
                tokens.append(MechanicToken(228, resource=int(Resource.OWNED_RELICS),
                                            amount=math.log1p(1)))
                tokens.extend(mechanic_tokens(entity.first_exordium_skip_marker))
        for option in entity.options:
            tokens.append(MechanicToken(190))
            if len(stage_ids) > 1:
                tokens.append(MechanicToken(211, amount=math.log1p(stage_ids[option.stage])))
            if option.next_stage is not None:
                tokens.append(MechanicToken(212,
                                            amount=math.log1p(stage_ids[option.next_stage])))
            if option.excluded_character is not None:
                tokens.append(MechanicToken(229,
                                            reward_character=int(option.excluded_character)))
            if option.opens_shop:
                tokens.append(MechanicToken(230, room_kind=int(RoomKind.SHOP),
                                            resource=int(Resource.PLAYER_GOLD)))
            if option.required_event_die_success is not None:
                tokens.append(MechanicToken(
                    216 if option.required_event_die_success else 217,
                    resource=int(Resource.DIE_ROLL)))
            if option.required_potion is not None:
                tokens.append(MechanicToken(218,
                                            resource=int(Resource.OWNED_POTIONS)))
                tokens.extend(mechanic_tokens(option.required_potion))
            for face in option.required_event_die_faces:
                tokens.append(MechanicToken(222, resource=int(Resource.DIE_ROLL),
                                            amount=math.log1p(face)))
            if option.consumes_event_die_relic_effect is not None:
                tokens.append(MechanicToken(223,
                                            effect_type=int(option.consumes_event_die_relic_effect),
                                            trigger=int(Trigger.DIE_MODIFY),
                                            resource=int(Resource.DIE_ROLL)))
            if option.encounter_pool:
                tokens.append(MechanicToken(220,
                                            resource=int(Resource.LIVING_ENEMIES),
                                            amount=math.log1p(len(option.encounter_pool)),
                                            probability=1 / len(option.encounter_pool)))
                for encounter in option.encounter_pool:
                    tokens.extend(mechanic_tokens(replace(encounter, reward=None)))
                assert option.combat_reward is not None
                tokens.extend(mechanic_tokens(option.combat_reward))
            if option.encounter_deck is not None:
                tokens.append(MechanicToken(225, room_kind=int(option.encounter_deck),
                                            resource=int(Resource.LIVING_ENEMIES),
                                            amount=math.log1p(1)))
                if option.combat_reward is not None:
                    tokens.extend(mechanic_tokens(option.combat_reward))
            if option.revealed_card_slot is not None:
                tokens.append(MechanicToken(199,
                                            resource=int(Resource.MASTER_DECK_CARDS),
                                            amount=math.log1p(option.revealed_card_slot + 1)))
            if option.only_if_no_revealed_cards:
                tokens.append(MechanicToken(200,
                                            resource=int(Resource.MASTER_DECK_CARDS)))
            if option.min_payable_relics:
                tokens.append(MechanicToken(205,
                                            resource=int(Resource.OWNED_RELICS),
                                            amount=math.log1p(option.min_payable_relics)))
            if option.min_potions:
                tokens.append(MechanicToken(207,
                                            resource=int(Resource.OWNED_POTIONS),
                                            amount=math.log1p(option.min_potions)))
            if option.min_gold:
                tokens.append(MechanicToken(191,
                                            resource=int(Resource.PLAYER_GOLD),
                                            amount=math.log1p(option.min_gold)))
            if option.min_master_deck_cards:
                tokens.append(MechanicToken(195,
                                            resource=int(Resource.MASTER_DECK_CARDS),
                                            amount=math.log1p(option.min_master_deck_cards)))
            if option.min_transformable_cards:
                tokens.append(MechanicToken(192,
                                            resource=int(Resource.MASTER_DECK_CARDS),
                                            amount=math.log1p(option.min_transformable_cards)))
            if option.min_upgradable_cards:
                tokens.append(MechanicToken(193,
                                            resource=int(Resource.MASTER_DECK_CARDS),
                                            amount=math.log1p(option.min_upgradable_cards)))
            if option.required_relic is not None:
                tokens.append(MechanicToken(196,
                                            resource=int(Resource.OWNED_RELICS)))
                tokens.extend(mechanic_tokens(option.required_relic))
            for effect in option.effects:
                tokens.extend(_nested_effect_tokens(effect))
        return tuple(tokens)
    if isinstance(entity, EncounterDefinition):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=8),
                  MechanicToken(187, resource=int(Resource.LIVING_ENEMIES),
                                amount=math.log1p(len(entity.enemies)))]
        pools = entity.variant_pools or (None,) * len(entity.enemies)
        pool_groups: dict[str, int] = {}
        pool_counts = {pool.key: sum(other is not None and other.key == pool.key
                                     for other in pools)
                       for pool in pools if pool is not None}
        for enemy, row, pool in zip(entity.enemies, entity.rows, pools):
            tokens.append(MechanicToken(186, resource=int(Resource.ENEMY_ROW),
                                        amount=math.log1p(row)))
            if pool is None:
                tokens.extend(mechanic_tokens(enemy))
            else:
                pool_group = pool_groups.setdefault(pool.key, len(pool_groups) + 1)
                probability = 1.0 / len(pool.variants)
                tokens.append(MechanicToken(188, resource=int(Resource.LIVING_ENEMIES),
                                            amount=math.log1p(len(pool.variants)),
                                            pool_group=pool_group,
                                            pool_draws=math.log1p(pool_counts[pool.key])))
                for variant in pool.variants:
                    tokens.append(MechanicToken(189, probability=probability))
                    tokens.extend(mechanic_tokens(variant))
        if entity.reward is not None:
            tokens.extend(mechanic_tokens(entity.reward))
        return tuple(tokens)
    if isinstance(entity, EncounterRewardDefinition):
        return (MechanicToken(1), MechanicToken(2, entity_type=7),
                *(token for effect in entity.effects
                  for token in _nested_effect_tokens(effect)))
    if isinstance(entity, CardDefinition):
        return _card_tokens(entity)
    if isinstance(entity, RelicDefinition):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=2)]
        if entity.price is not None:
            tokens.append(MechanicToken(202, resource=int(Resource.RELIC_TRADE_VALUE),
                                        amount=math.log1p(entity.price)))
        if entity.initial_charges is not None:
            tokens.append(MechanicToken(154, resource=int(Resource.RELIC_CHARGES),
                                        amount=math.log1p(entity.initial_charges)))
        for card_kind in entity.upgrade_obtained_kinds:
            tokens.append(MechanicToken(155, trigger=int(Trigger.CARD_OBTAIN_ATTEMPT),
                                        resource=int(Resource.MASTER_DECK_CARDS),
                                        card_kind=int(card_kind), amount=math.log1p(1)))
        if entity.free_upgrade_in_late_elite:
            tokens.append(MechanicToken(156, resource=int(Resource.RUN_REGION),
                                        room_kind=int(RoomKind.ELITE),
                                        amount=math.log1p(RunRegion.CITY)))
        if entity.payment_requires_charge:
            tokens.append(MechanicToken(157, resource=int(Resource.RELIC_CHARGES)))
        if entity.consumed_when_charges_deplete:
            tokens.append(MechanicToken(158, resource=int(Resource.OWNED_RELICS)))
        if entity.prevents_potion_obtain:
            tokens.append(MechanicToken(159,
                                        trigger=int(Trigger.POTION_OBTAIN_ATTEMPT),
                                        resource=int(Resource.OWNED_POTIONS)))
        if entity.usable_as_payment is not None:
            tokens.append(MechanicToken(146 if entity.usable_as_payment else 147,
                                        resource=int(Resource.OWNED_RELICS)))
        for card_kind in entity.prevent_card_obtain_kinds:
            tokens.append(MechanicToken(148, trigger=int(Trigger.CARD_OBTAIN_ATTEMPT),
                                        resource=int(Resource.MASTER_DECK_CARDS),
                                        card_kind=int(card_kind)))
        if entity.prevents_campfire_rest:
            tokens.append(MechanicToken(150, trigger=int(Trigger.CAMPFIRE_REST),
                                        resource=int(Resource.PLAYER_HP)))
        if entity.prevents_campfire_smith:
            tokens.append(MechanicToken(151, trigger=int(Trigger.CAMPFIRE_SMITH),
                                        resource=int(Resource.MASTER_DECK_CARDS)))
        if entity.consumed_on_equip:
            tokens.append(MechanicToken(152, trigger=int(Trigger.EQUIP),
                                        resource=int(Resource.OWNED_RELICS)))
        if entity.redraw_when_offered_for_purchase:
            tokens.append(MechanicToken(274,
                                        trigger=int(Trigger.RELIC_OFFER_FOR_PURCHASE),
                                        resource=int(Resource.RELIC_REWARD_DECK),
                                        amount=math.log1p(1)))
        if entity.run_active_effects:
            tokens.append(MechanicToken(4, trigger=int(Trigger.RUN_RELIC_ACTIVATE),
                                        probability=1.0))
            for effect in entity.run_active_effects:
                tokens.extend(_nested_effect_tokens(effect))
        if entity.consumed_on_run_activation:
            tokens.append(MechanicToken(160,
                                        trigger=int(Trigger.RUN_RELIC_ACTIVATE),
                                        resource=int(Resource.OWNED_RELICS)))
        if entity.retain_unused_energy:
            tokens.append(MechanicToken(67, trigger=int(Trigger.TURN_START),
                                        resource=int(Resource.ENERGY),
                                        amount=math.log1p(ENERGY_CAP)))
        if entity.x_effect_bonus:
            tokens.append(MechanicToken(110, resource=int(Resource.ENERGY),
                                        amount=math.log1p(entity.x_effect_bonus)))
        if entity.stored_resource is not None:
            tokens.append(MechanicToken(37, resource=int(entity.stored_resource),
                                        amount=math.log1p(entity.resource_capacity)))
            tokens.append(MechanicToken(4, trigger=int(Trigger.RELIC_ACTIVATE),
                                        resource=int(entity.stored_resource), probability=1.0))
            for effect in entity.resource_action_effects:
                tokens.extend(_nested_effect_tokens(effect))
            if entity.stored_resource == Resource.MIRACLES:
                tokens.append(MechanicToken(83, resource=int(Resource.CARD_COST),
                                            effect_type=int(EffectType.GAIN_MIRACLES),
                                            amount=math.log1p(1)))
                tokens.append(MechanicToken(84, resource=int(Resource.ENERGY),
                                            effect_type=int(EffectType.GAIN_MIRACLES),
                                            amount=math.log1p(entity.resource_capacity)))
                tokens.append(MechanicToken(317, resource=int(Resource.ENERGY),
                                            effect_type=int(EffectType.GAIN_ENERGY),
                                            trigger=int(Trigger.CARD_PLAYED),
                                            amount=math.log1p(1)))
        if entity.active_effects:
            tokens.append(MechanicToken(4, trigger=int(Trigger.DIE_MODIFY)
                                        if all(effect.type in (EffectType.REROLL_DIE,
                                                               EffectType.ADJUST_DIE_UP,
                                                               EffectType.ADJUST_DIE_DOWN)
                                               for effect in entity.active_effects)
                                        else int(Trigger.RELIC_ACTIVATE),
                                        probability=1.0))
            if entity.active_uses_per_combat:
                tokens.append(MechanicToken(29,
                                            amount=math.log1p(entity.active_uses_per_combat)))
            if entity.active_uses_per_turn:
                tokens.append(MechanicToken(103, trigger=int(Trigger.TURN_START),
                                            amount=math.log1p(entity.active_uses_per_turn)))
            for roll in entity.active_die_rolls:
                tokens.append(MechanicToken(104, trigger=int(Trigger.DIE_LOCK),
                                            resource=int(Resource.DIE_ROLL),
                                            amount=math.log1p(roll)))
            if entity.active_requires_player_hp_loss:
                tokens.append(MechanicToken(58, resource=int(Resource.PLAYER_HP)))
            if entity.active_requires_power_played_this_turn:
                tokens.append(MechanicToken(69, trigger=int(Trigger.POWER_CARD_PLAYED),
                                            resource=int(Resource.POWERS_PLAYED_THIS_TURN),
                                            amount=math.log1p(1)))
            if entity.active_window_power is not None:
                tokens.append(MechanicToken(186, trigger=int(Trigger.RELIC_ACTIVATE)))
                tokens.extend(_power_tokens(entity.active_window_power))
            for effect in entity.active_effects:
                tokens.extend(_nested_effect_tokens(effect))
        if entity.passive_effects:
            tokens.append(MechanicToken(4, trigger=int(Trigger.EQUIP), probability=1.0))
            for effect in entity.passive_effects:
                tokens.extend(_nested_effect_tokens(effect))
        for triggered in entity.triggered_effects:
            tokens.append(MechanicToken(4, trigger=int(triggered.trigger),
                                        probability=triggered.probability))
            if triggered.requires_character is not None:
                tokens.append(MechanicToken(312, required_character=int(triggered.requires_character)))
            for roll in triggered.requires_die_rolls:
                tokens.append(MechanicToken(187, trigger=int(Trigger.DIE_LOCK),
                                            resource=int(Resource.DIE_ROLL),
                                            amount=math.log1p(roll)))
            if triggered.requires_stance is not None:
                tokens.append(MechanicToken(80, resource=int(Resource.PLAYER_STANCE),
                                            stance=int(triggered.requires_stance)))
            if triggered.requires_living_enemy:
                tokens.append(MechanicToken(28))
            if triggered.requires_combat_continuing:
                tokens.append(MechanicToken(306, trigger=int(triggered.trigger),
                                            resource=int(Resource.LIVING_ENEMIES)))
            if triggered.requires_attack:
                tokens.append(MechanicToken(299, trigger=int(Trigger.ATTACK_CARD_PLAYED)))
            if triggered.requires_non_ending_region:
                tokens.append(MechanicToken(149, resource=int(Resource.RUN_REGION)))
            if triggered.defer_to_action_end:
                tokens.append(MechanicToken(40))
            if triggered.scale_with_trigger_amount:
                resource = (Resource.ENEMY_HP if triggered.trigger in (
                            Trigger.ENEMY_HP_LOST, Trigger.ENEMY_DAMAGE_HP_LOST)
                            else Resource.ENEMY_DEBUFF_TOKENS)
                tokens.append(MechanicToken(59, resource=int(resource)))
            if triggered.max_triggers_per_turn is not None:
                tokens.append(MechanicToken(60, resource=int(Resource.TRIGGER_USES_THIS_TURN),
                                            amount=math.log1p(triggered.max_triggers_per_turn)))
            if triggered.max_triggers_per_combat is not None:
                tokens.append(MechanicToken(68, resource=int(Resource.TRIGGER_USES_THIS_COMBAT),
                                            amount=math.log1p(triggered.max_triggers_per_combat)))
            if triggered.max_player_block_exclusive is not None:
                tokens.append(MechanicToken(61, resource=int(Resource.PLAYER_BLOCK),
                                            amount=math.log1p(triggered.max_player_block_exclusive)))
            if triggered.max_player_hp_exclusive is not None:
                tokens.append(MechanicToken(70, resource=int(Resource.PLAYER_HP),
                                            amount=math.log1p(triggered.max_player_hp_exclusive)))
            if triggered.drawn_card_kinds or triggered.drawn_card_tags:
                tokens.append(MechanicToken(53))
                tokens.extend(MechanicToken(52, card_kind=int(kind))
                              for kind in triggered.drawn_card_kinds)
                tokens.extend(MechanicToken(301, card_tag=int(tag))
                              for tag in triggered.drawn_card_tags)
            for effect in triggered.effects:
                tokens.extend(_nested_effect_tokens(effect))
        if entity.die_ability_effects or entity.die_ability_options:
            tokens.append(MechanicToken(4, trigger=int(Trigger.DIE_ABILITY),
                                        probability=1.0))
            if entity.die_two_compatible:
                tokens.append(MechanicToken(30, amount=math.log1p(2),
                                            resource=int(Resource.DIE_ROLL)))
            for effect in entity.die_ability_effects:
                tokens.extend(_nested_effect_tokens(effect))
            for option in entity.die_ability_options:
                tokens.append(MechanicToken(31))
                for effect in option:
                    tokens.extend(_nested_effect_tokens(effect))
            if entity.die_two_ability_effects:
                tokens.append(MechanicToken(4, trigger=int(Trigger.DIE_COPY_TWO_USED),
                                            probability=1.0))
                for effect in entity.die_two_ability_effects:
                    tokens.extend(_nested_effect_tokens(effect))
        return tuple(tokens)
    if isinstance(entity, EnemyDefinition):
        tokens = [MechanicToken(1), MechanicToken(2, entity_type=3),
                  MechanicToken(6, resource=int(Resource.ENEMY_HP),
                                amount=math.log1p(entity.hp))]
        if entity.on_first_defeat_effects:
            tokens.append(MechanicToken(135, trigger=int(Trigger.ENEMY_DEFEATED),
                                        resource=int(Resource.ENEMY_PHASE)))
            for effect in entity.on_first_defeat_effects:
                tokens.extend(_nested_effect_tokens(effect))
            if entity.on_first_defeat_next_move_index is not None:
                tokens.append(MechanicToken(
                    175, trigger=int(Trigger.ENEMY_DEFEATED),
                    resource=int(Resource.ENEMY_PHASE),
                    amount=math.log1p(entity.on_first_defeat_next_move_index + 1)))
        if entity.on_first_hp_loss_move is not None:
            tokens.append(MechanicToken(161, trigger=int(Trigger.ENEMY_HP_LOST),
                                        resource=int(Resource.ENEMY_PHASE)))
            if entity.on_first_hp_loss_move.acts_last:
                tokens.append(MechanicToken(296, trigger=int(Trigger.ENEMY_TURN)))
            for effect in entity.on_first_hp_loss_move.effects:
                tokens.extend(_nested_effect_tokens(effect))
        if (entity.on_block_broken_effects or
                entity.on_block_broken_next_move_index is not None):
            tokens.append(MechanicToken(177,
                                        trigger=int(Trigger.ENEMY_BLOCK_BROKEN),
                                        resource=int(Resource.ENEMY_BLOCK)))
            if entity.on_block_broken_required_power is not None:
                tokens.extend(_power_tokens(entity.on_block_broken_required_power))
            for effect in entity.on_block_broken_effects:
                tokens.extend(_nested_effect_tokens(effect))
            if entity.on_block_broken_next_move_index is not None:
                tokens.append(MechanicToken(
                    175, trigger=int(Trigger.ENEMY_BLOCK_BROKEN),
                    resource=int(Resource.ENEMY_PHASE),
                    amount=math.log1p(entity.on_block_broken_next_move_index + 1)))
        if entity.on_ally_defeat_keys:
            tokens.append(MechanicToken(165, trigger=int(Trigger.ALLY_DEFEATED),
                                        resource=int(Resource.LIVING_ENEMIES)))
            for effect in entity.on_ally_defeat_effects:
                tokens.extend(_nested_effect_tokens(effect))
            if entity.on_ally_defeat_move is not None:
                tokens.append(MechanicToken(166, trigger=int(Trigger.ENEMY_TURN),
                                            resource=int(Resource.ENEMY_PHASE)))
                if entity.on_ally_defeat_move.acts_last:
                    tokens.append(MechanicToken(296, trigger=int(Trigger.ENEMY_TURN)))
                for effect in entity.on_ally_defeat_move.effects:
                    tokens.extend(_nested_effect_tokens(effect))
        if entity.on_lethal_move is not None:
            tokens.append(MechanicToken(169, trigger=int(Trigger.LETHAL_HP_LOSS),
                                        resource=int(Resource.ENEMY_HP)))
            if entity.lethal_phase_counts_as_kill:
                tokens.append(MechanicToken(304,
                                            trigger=int(Trigger.LETHAL_HP_LOSS),
                                            resource=int(Resource.ENEMY_HP)))
            for effect in entity.on_lethal_effects:
                tokens.extend(_nested_effect_tokens(effect))
            tokens.append(MechanicToken(180, trigger=int(Trigger.ENEMY_TURN),
                                        resource=int(Resource.ENEMY_PHASE)))
            if entity.on_lethal_move.acts_last:
                tokens.append(MechanicToken(296, trigger=int(Trigger.ENEMY_TURN)))
            for effect in entity.on_lethal_move.effects:
                tokens.extend(_nested_effect_tokens(effect))
            if entity.on_lethal_move.next_move_index is not None:
                tokens.append(MechanicToken(
                    175, trigger=int(Trigger.ENEMY_TURN),
                    resource=int(Resource.ENEMY_PHASE),
                    amount=math.log1p(entity.on_lethal_move.next_move_index + 1)))
        if entity.prebattle_effects:
            tokens.append(MechanicToken(4, trigger=int(Trigger.PRE_BATTLE), probability=1.0))
            for effect in entity.prebattle_effects:
                tokens.extend(_nested_effect_tokens(effect))
        if entity.scripted_moves:
            for index, move in enumerate(entity.scripted_moves):
                tokens.append(MechanicToken(22, trigger=int(Trigger.ENEMY_TURN),
                                            amount=math.log1p(index + 1)))
                if move.acts_last:
                    tokens.append(MechanicToken(296, trigger=int(Trigger.ENEMY_TURN)))
                for effect in move.effects:
                    tokens.extend(_nested_effect_tokens(effect))
                if entity.facing_effects_by_move:
                    tokens.append(MechanicToken(183,
                                                trigger=int(Trigger.TURN_START_AFTER_INTENT),
                                                resource=int(Resource.ENEMY_ROW),
                                                amount=math.log1p(index + 1)))
                    for effect in entity.facing_effects_by_move[index]:
                        tokens.extend(_nested_effect_tokens(effect))
                if move.next_move_index is not None:
                    tokens.append(MechanicToken(172, resource=int(Resource.ENEMY_PHASE),
                                                amount=math.log1p(move.next_move_index + 1)))
                if move.next_if_summons_alive is not None:
                    tokens.append(MechanicToken(173, resource=int(Resource.LIVING_ENEMIES),
                                                amount=math.log1p(move.next_if_summons_alive + 1)))
                    tokens.append(MechanicToken(174, resource=int(Resource.LIVING_ENEMIES),
                                                amount=math.log1p(move.next_if_no_summons + 1)))
            if entity.moves:
                tokens.append(MechanicToken(35, trigger=int(Trigger.ENEMY_TURN),
                                            amount=math.log1p(len(entity.scripted_moves))))
            elif entity.scripted_loop_start is not None:
                tokens.append(MechanicToken(34,
                                            amount=math.log1p(entity.scripted_loop_start + 1)))
            else:
                tokens.append(MechanicToken(23))
        if entity.moves:
            for move in entity.moves:
                tokens.append(MechanicToken(4, probability=len(move.rolls) / 6))
                tokens.extend(MechanicToken(14, amount=float(roll)) for roll in sorted(move.rolls))
                if move.acts_last:
                    tokens.append(MechanicToken(296, trigger=int(Trigger.ENEMY_TURN)))
                if move.intent_effects:
                    tokens.append(MechanicToken(4, trigger=int(Trigger.DIE_LOCK),
                                                probability=1.0))
                    for effect in move.intent_effects:
                        tokens.extend(_nested_effect_tokens(effect))
                    tokens.append(MechanicToken(4, trigger=int(Trigger.ENEMY_TURN),
                                                probability=1.0))
                for effect in move.effects:
                    tokens.extend(_nested_effect_tokens(effect))
        if not entity.scripted_moves and not entity.moves:
            tokens.append(_effect_token(Effect(EffectType.DEAL_DAMAGE, entity.attack, Target.PLAYER)))
        return tuple(tokens)
    if isinstance(entity, PotionDefinition):
        return (MechanicToken(1), MechanicToken(2, entity_type=4),
                *((MechanicToken(4, trigger=int(Trigger.DIE_MODIFY)),)
                  if any(effect.type == EffectType.SELECT_DIE_ROLL
                         for effect in entity.effects) else ()),
                *(token for effect in entity.effects for token in _nested_effect_tokens(effect)),
                *(token for triggered in entity.triggered_effects
                  for token in (MechanicToken(4, trigger=int(triggered.trigger),
                                             probability=triggered.probability),
                                *((MechanicToken(312, required_character=int(triggered.requires_character)),)
                                  if triggered.requires_character is not None else ()),
                                *((MechanicToken(80, resource=int(Resource.PLAYER_STANCE),
                                                 stance=int(triggered.requires_stance)),)
                                  if triggered.requires_stance is not None else ()),
                                *((MechanicToken(40),) if triggered.defer_to_action_end else ()),
                                *((MechanicToken(60,
                                                 resource=int(Resource.TRIGGER_USES_THIS_TURN),
                                                 amount=math.log1p(triggered.max_triggers_per_turn)),)
                                  if triggered.max_triggers_per_turn is not None else ()),
                                *((MechanicToken(68,
                                                 resource=int(Resource.TRIGGER_USES_THIS_COMBAT),
                                                 amount=math.log1p(triggered.max_triggers_per_combat)),)
                                  if triggered.max_triggers_per_combat is not None else ()),
                                *(nested for effect in triggered.effects
                                  for nested in _nested_effect_tokens(effect)))))
    if isinstance(entity, OrbDefinition):
        return _orb_tokens(entity)
    if isinstance(entity, PowerDefinition):
        return _power_tokens(entity)
    raise TypeError(f"unsupported entity: {type(entity)}")


DEFAULT_MAX_TOKENS = 512


class SemanticEntityEncoder(nn.Module):
    """Maps variable length structured mechanics to one fixed width vector."""

    def __init__(self, embedding_dim: int = 64, heads: int = 4, layers: int = 2,
                 max_tokens: int = DEFAULT_MAX_TOKENS) -> None:
        super().__init__()
        if embedding_dim <= 0 or embedding_dim % heads or layers <= 0 or max_tokens < 2:
            raise ValueError("invalid Transformer dimensions")
        self.max_tokens = max_tokens
        self.kind_embedding = nn.Embedding(319, embedding_dim, padding_idx=0)
        self.entity_embedding = nn.Embedding(14, embedding_dim, padding_idx=0)
        self.effect_embedding = nn.Embedding(max(EffectType) + 1, embedding_dim, padding_idx=0)
        self.target_embedding = nn.Embedding(max(Target) + 1, embedding_dim, padding_idx=0)
        self.trigger_embedding = nn.Embedding(max(Trigger) + 1, embedding_dim, padding_idx=0)
        self.resource_embedding = nn.Embedding(max(Resource) + 1, embedding_dim, padding_idx=0)
        self.card_tag_embedding = nn.Embedding(max(CardTag) + 1, embedding_dim, padding_idx=0)
        self.card_kind_embedding = nn.Embedding(max(CardKind) + 1, embedding_dim, padding_idx=0)
        self.card_rarity_embedding = nn.Embedding(max(CardRarity) + 1, embedding_dim, padding_idx=0)
        self.reward_character_embedding = nn.Embedding(max(BoardGameClass) + 1, embedding_dim, padding_idx=0)
        self.required_character_embedding = nn.Embedding(max(BoardGameClass) + 1, embedding_dim, padding_idx=0)
        self.excluded_character_embedding = nn.Embedding(max(BoardGameClass) + 1, embedding_dim, padding_idx=0)
        self.act_key_embedding = nn.Embedding(max(ActKey) + 1, embedding_dim, padding_idx=0)
        self.damage_kind_embedding = nn.Embedding(max(DamageKind) + 1, embedding_dim, padding_idx=0)
        self.stance_embedding = nn.Embedding(max(Stance) + 1, embedding_dim, padding_idx=0)
        self.room_kind_embedding = nn.Embedding(max(RoomKind) + 1, embedding_dim, padding_idx=0)
        self.pool_group_embedding = nn.Embedding(64, embedding_dim, padding_idx=0)
        self.hand_condition_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.snapshot_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.enemy_roll_condition_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.attacks_in_hand_condition_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.enemy_defeat_condition_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.retained_last_turn_condition_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.moved_card_cost_zero_embedding = nn.Embedding(2, embedding_dim, padding_idx=0)
        self.position_embedding = nn.Embedding(max_tokens, embedding_dim)
        self.numeric = nn.Linear(27, embedding_dim, bias=False)
        layer = nn.TransformerEncoderLayer(embedding_dim, heads, embedding_dim * 2,
                                           dropout=0.0, batch_first=True, norm_first=True)
        self.transformer = nn.TransformerEncoder(layer, layers, enable_nested_tensor=False)
        self.output_norm = nn.LayerNorm(embedding_dim)

    def forward(self, entities: Entity | Sequence[Entity]) -> Tensor:
        single = isinstance(entities, (CardDefinition, RelicDefinition, EnemyDefinition,
                                       PotionDefinition, OrbDefinition, PowerDefinition,
                                       EncounterDefinition, EncounterRewardDefinition,
                                       EventDefinition, NeowOption,
                                       NeowQuickStartOpening,
                                       NeowQuickStartTransform,
                                       NeowQuickStartDieFace,
                                       NeowQuickStartPotion,
                                       NeowQuickStartRelics,
                                       NeowQuickStartBossChest,
                                       NeowQuickStartRareCards,
                                       NeowQuickStartLaterCards,
                                       NeowQuickStartRemoval,
                                       NeowQuickStartUpgrades,
                                       NeowQuickStartMerchant,
                                       NeowQuickStartDestination,
                                       NeowDailyBlessing, NeowDailySealedDeck,
                                       DailyModifierDefinition, MapRoom,
                                       MapRoomObservation,
                                       CardRewardSource,
                                       CampfireRecall, SapphireKeyChoice,
                                       ActFourGate, AscensionStartingCard,
                                       AscensionMaxHpLoss,
                                       AscensionStartingHpBelowMax,
                                       AscensionTransitionHeal, DoubleBossRule,
                                       ActCardRewardShuffle,
                                       CombatCardRewardRule))
        batch = [entities] if single else list(entities)
        if not batch:
            raise ValueError("at least one entity is required")
        sequences = [mechanic_tokens(entity) for entity in batch]
        width = max(map(len, sequences))
        if width > self.max_tokens:
            raise ValueError(f"entity exceeds max_tokens={self.max_tokens}")
        device = self.kind_embedding.weight.device
        categories = torch.zeros((len(batch), width, 24), dtype=torch.long, device=device)
        numbers = torch.zeros((len(batch), width, 27), dtype=torch.float32, device=device)
        padding = torch.ones((len(batch), width), dtype=torch.bool, device=device)
        for row, sequence in enumerate(sequences):
            for col, token in enumerate(sequence):
                categories[row, col] = torch.tensor(
                    [token.kind, token.entity_type, token.effect_type,
                     token.target, token.trigger, token.resource, token.card_tag,
                     token.damage_kind, token.hand_size_condition,
                     token.snapshot_before_effects, token.enemy_roll_condition,
                     token.attacks_in_hand_condition,
                     token.enemy_defeat_condition, token.card_kind,
                     token.retained_last_turn_condition,
                     token.moved_card_cost_zero, token.stance,
                     token.room_kind, token.pool_group,
                     token.card_rarity, token.reward_character,
                     token.act_key, token.required_character,
                     token.excluded_character], device=device)
                numbers[row, col] = torch.tensor(
                    [token.amount, token.probability, token.strength_multiplier,
                     token.bonus_if_enemy_full_hp, token.bonus_per_strike_in_hand,
                     token.bonus_if_last_discard_cost_zero, token.min_orbs,
                     token.bonus_per_power_played, token.x_repeat_per_energy,
                     token.x_bonus_repeats, token.x_amount_per_energy,
                     token.max_hand_size, token.min_chosen_cards,
                     token.max_enemy_roll, token.min_enemy_roll,
                     token.bonus_per_orb, token.extra_orb_hits,
                     token.max_attacks_in_hand,
                     token.bonus_if_enemy_poisoned,
                     token.bonus_on_first_turn,
                     token.extra_skill_hits, token.min_shivs,
                     token.bonus_if_shivs, token.per_hand_discard,
                     token.min_player_gold, token.bonus_if_player_gold,
                     token.pool_draws], device=device
                )
            padding[row, :len(sequence)] = False
        positions = torch.arange(width, device=device).unsqueeze(0)
        x = (self.kind_embedding(categories[..., 0]) +
             self.entity_embedding(categories[..., 1]) +
             self.effect_embedding(categories[..., 2]) +
             self.target_embedding(categories[..., 3]) +
             self.trigger_embedding(categories[..., 4]) +
             self.resource_embedding(categories[..., 5]) +
             self.card_tag_embedding(categories[..., 6]) +
             self.card_kind_embedding(categories[..., 13]) +
             self.card_rarity_embedding(categories[..., 19]) +
             self.reward_character_embedding(categories[..., 20]) +
             self.required_character_embedding(categories[..., 22]) +
             self.excluded_character_embedding(categories[..., 23]) +
             self.act_key_embedding(categories[..., 21]) +
             self.damage_kind_embedding(categories[..., 7]) +
             self.hand_condition_embedding(categories[..., 8]) +
             self.snapshot_embedding(categories[..., 9]) +
             self.enemy_roll_condition_embedding(categories[..., 10]) +
             self.attacks_in_hand_condition_embedding(categories[..., 11]) +
             self.enemy_defeat_condition_embedding(categories[..., 12]) +
             self.retained_last_turn_condition_embedding(categories[..., 14]) +
             self.moved_card_cost_zero_embedding(categories[..., 15]) +
             self.stance_embedding(categories[..., 16]) +
             self.room_kind_embedding(categories[..., 17]) +
             self.pool_group_embedding(categories[..., 18]) +
             self.position_embedding(positions) + self.numeric(numbers))
        x = self.transformer(x, src_key_padding_mask=padding)
        result = self.output_norm(x[:, 0])
        return result[0] if single else result
