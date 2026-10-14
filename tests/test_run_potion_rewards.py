"""Combat-end potion rewards remain explicit claim, skip, or replace choices."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, RelicDefinition,
                           Resource, RoomKind, Target, Trigger, TriggeredEffect,
                           UsePotion, begin_combat, enter_room,
                           claim_potion_reward, finish_combat, new_run,
                           skip_potion_reward, step)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                      ENERGY_POTION,
                                                      FIRE_POTION)
from spire_rl.game.content.board_game.relics import SOZU

REWARD = RelicDefinition("test-potion-reward", (
    TriggeredEffect(Trigger.COMBAT_REWARD, 1.0, (
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
    )),
))


def _win(run):
    combat = begin_combat(run, EnemyDefinition("dummy", 4, 0))
    return finish_combat(run, step(combat, UsePotion(0)))


def test_reward_draws_from_run_deck_and_waits_for_claim() -> None:
    run = new_run((), {}, player_hp=10, relics=(REWARD,),
                  potions=(FIRE_POTION,), potion_deck=(BLOCK_POTION.key,
                                                     ENERGY_POTION.key))
    won = _win(run)
    assert won.potions == ()
    assert won.pending_potion_rewards == (BLOCK_POTION,)
    assert won.potion_deck == (ENERGY_POTION.key, BLOCK_POTION.key)
    with pytest.raises(ValueError, match="resolve potion rewards"):
        begin_combat(won, EnemyDefinition("next", 4, 0))
    with pytest.raises(ValueError, match="resolve potion rewards"):
        enter_room(won, RoomKind.EVENT)
    claimed = claim_potion_reward(won, 0)
    assert claimed.potions == (BLOCK_POTION,)
    assert claimed.pending_potion_rewards == ()
    assert won.pending_potion_rewards == (BLOCK_POTION,)


def test_full_inventory_can_replace_or_skip_reward() -> None:
    run = new_run((), {}, player_hp=10, relics=(REWARD,),
                  potions=(FIRE_POTION, BLOCK_POTION), potion_capacity=2,
                  potion_deck=(ENERGY_POTION.key,))
    won = _win(run)
    assert won.potions == (BLOCK_POTION,)
    filled = claim_potion_reward(won, 0)
    assert filled.potions == (BLOCK_POTION, ENERGY_POTION)
    another = new_run((), {}, player_hp=10, relics=(REWARD,),
                      potions=(FIRE_POTION, BLOCK_POTION), potion_capacity=2,
                      potion_deck=(ENERGY_POTION.key,))
    # A full inventory remains full if combat was won by another action.
    combat = begin_combat(another, EnemyDefinition("dummy", 1, 0))
    combat.enemy_hp = 0
    reward = finish_combat(another, combat)
    with pytest.raises(ValueError, match="replace or skip"):
        claim_potion_reward(reward, 0)
    replaced = claim_potion_reward(reward, 0, replace_index=1)
    assert replaced.potions == (FIRE_POTION, ENERGY_POTION)
    skipped = skip_potion_reward(reward, 0)
    assert skipped.potions == another.potions
    assert skipped.pending_potion_rewards == ()


def test_sozu_blocks_reward_claim_but_source_draw_occurs() -> None:
    run = new_run((), {}, player_hp=10, relics=(REWARD, SOZU),
                  potions=(FIRE_POTION,), potion_deck=(BLOCK_POTION.key,))
    won = _win(run)
    assert won.pending_potion_rewards == (BLOCK_POTION,)
    claimed = claim_potion_reward(won, 0)
    assert claimed.potions == ()
    assert claimed.pending_potion_rewards == ()


def test_reward_timing_and_potion_resource_are_encoded() -> None:
    tokens = mechanic_tokens(REWARD)
    assert any(token.trigger == Trigger.COMBAT_REWARD for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_POTIONS
               and token.resource == Resource.OWNED_POTIONS for token in tokens)
