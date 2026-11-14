from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, Trigger, UsePotion, UseShiv,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import CUNNING_POTION
from spire_rl.game.content.board_game.powers import ENVENOM, POWERS
from spire_rl.game.engine import _resolve


def test_envenom_stacks_poison_per_normal_attack_even_when_blocked():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ENVENOM))
    state.enemy_block = 1
    state.hand = ["BGStrike_G"]
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.enemy_block, after.enemy_poison) == (20, 0, 2)
    assert after.power_stacks[ENVENOM.key] == 2


def test_envenom_applies_to_virtual_normal_shiv_attacks():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ENVENOM))
    state.shivs = 1
    after = step(state, UseShiv())
    assert (after.enemy_hp, after.enemy_poison, after.shivs) == (19, 1, 0)


def test_envenom_applies_once_to_each_cunning_potion_attack():
    state = new_game(deck=(), cards=CARDS, potions=(CUNNING_POTION,),
                     enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ENVENOM))
    after = step(state, UsePotion(0))
    for _ in range(3):
        after = step(after, ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.enemy_poison, after.attacks_played_this_turn) == (17, 3, 3)


def test_envenom_registered_and_encodes_trigger_poison_resource():
    assert POWERS[ENVENOM.key] is ENVENOM
    tokens = mechanic_tokens(ENVENOM)
    assert any(token.trigger == Trigger.PLAYER_NORMAL_ATTACK for token in tokens)
    assert any(token.kind == 40 for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON and
               token.resource == Resource.ENEMY_POISON for token in tokens)


def test_envenom_poison_follows_each_area_hit_to_its_enemy():
    state = new_game(deck=(), cards=CARDS, enemies=tuple(
        EnemyDefinition(f"envenom-{index}", 10, 0) for index in range(4)),
        enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ENVENOM))
    state.hand = ["BGDaggerSpray"]
    result = step(step(state, PlayCard(0)), ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in result.enemy_members] == [10, 8, 8, 8]
    assert [enemy.poison for enemy in result.enemy_members] == [0, 2, 2, 2]

    tokens = mechanic_tokens(ENVENOM)
    poison = next(token for token in tokens
                  if token.kind == 5 and token.effect_type == EffectType.APPLY_POISON)
    assert poison.target == Target.ENEMY
    assert poison.resource == Resource.ENEMY_POISON
    assert poison.amount == log1p(1)
