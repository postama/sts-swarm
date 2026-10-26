import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           Target, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import CUNNING_POTION, POTIONS
from spire_rl.game.content.board_game.enemies.red_louse import ENEMY as RED_LOUSE


def test_cunning_potion_throws_three_free_shivs_without_accuracy_or_tokens():
    state = new_game(deck=(), potions=(CUNNING_POTION,), enemy_hp=20, enemy_attack=0)
    state.shivs = 2
    state.shiv_damage_bonus = 3
    state.player_strength = 1
    pending = step(state, UsePotion(0))
    assert (pending.enemy_hp, pending.shivs, pending.potions) == (20, 2, [])
    after = pending
    for _ in range(3):
        assert legal_actions(after) == (ChooseEnemyTarget(0),)
        after = step(after, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.shivs, after.potions) == (14, 2, [])
    assert (after.attacks_played_this_turn, after.cards_played_this_turn) == (3, 0)
    assert state.potions == [CUNNING_POTION]


def test_cunning_potion_chooses_each_shiv_target_separately():
    state = new_game(deck=(), potions=(CUNNING_POTION,),
                     enemies=(EnemyDefinition("first", 10, 0),
                              EnemyDefinition("second", 10, 0)))
    pending = step(state, UsePotion(0))
    for index in (1, 0, 1):
        assert set(legal_actions(pending)) == {
            ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
        pending = step(pending, ChooseEnemyTarget(index))
    assert (pending.enemy_hp, pending.enemy_members[1].hp) == (9, 8)


def test_cunning_potion_triggers_curl_up_between_separate_shiv_attacks():
    state = new_game(deck=(), potions=(CUNNING_POTION,), enemy=RED_LOUSE)
    assert (state.enemy_hp, state.enemy_curl_up, state.enemy_block) == (3, 2, 0)

    after = step(state, UsePotion(0))
    after = step(after, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.enemy_curl_up, after.enemy_block) == (2, 0, 2)
    assert after.enemy_power_stacks == {}

    after = step(after, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.enemy_block) == (2, 1)
    after = step(after, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.enemy_block) == (2, 0)
    assert after.attacks_played_this_turn == 3


def test_cunning_potion_registered_and_encodes_three_virtual_attacks():
    assert POTIONS[CUNNING_POTION.key] is CUNNING_POTION
    tokens = mechanic_tokens(CUNNING_POTION)
    assert any(token.effect_type == EffectType.PLAY_VIRTUAL_ATTACK
               and token.target == Target.CHOSEN_ENEMY
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
