"""Encounter rewards use typed effects and the run's existing reward queues."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EncounterRewardDefinition, EnemyDefinition, EffectType,
                           RoomKind, begin_combat, enter_room, finish_combat,
                           new_run)
from spire_rl.game.content.board_game.potions import BLOCK_POTION


def _won_combat(run):
    combat = begin_combat(run, EnemyDefinition("reward_fixture", 1, 0))
    combat.enemy_hp = 0
    return combat


def test_encounter_reward_queues_gold_potion_relic_and_upgrade():
    reward = EncounterRewardDefinition("reward_fixture", 2, True, True, True)
    run = new_run((), {}, player_hp=10,
                  potion_deck=(BLOCK_POTION.key,),
                  relic_deck=("BGBlood Vial",))
    finished = finish_combat(run, _won_combat(run), encounter_reward=reward)
    assert finished.pending_gold_rewards == (2,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
    assert finished.pending_upgrade_rewards == 1
    assert [effect.type for effect in reward.effects] == [
        EffectType.OFFER_GOLD_REWARD, EffectType.GAIN_RANDOM_POTIONS,
        EffectType.GAIN_RANDOM_RELIC_REWARDS,
        EffectType.OFFER_MASTER_DECK_CARD_UPGRADE]


def test_boss_gold_modifier_and_mechanics_based_encoding():
    reward = EncounterRewardDefinition("boss_fixture", gold=3)
    run = enter_room(new_run((), {}, player_hp=10), RoomKind.BOSS)
    finished = finish_combat(run, _won_combat(run),
                             encounter_reward=reward, ascension=10)
    assert finished.pending_gold_rewards == (2,)
    assert mechanic_tokens(reward) == mechanic_tokens(
        EncounterRewardDefinition("renamed", gold=3))
    assert any(token.effect_type == EffectType.OFFER_GOLD_REWARD
               for token in mechanic_tokens(reward))
    with pytest.raises(ValueError, match="ascension"):
        finish_combat(run, _won_combat(run), encounter_reward=reward,
                      ascension=21)
