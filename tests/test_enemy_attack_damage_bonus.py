"""Enemy damage-taken bonuses modify normal Attacks before Block and HP."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, PlayCard, PotionDefinition,
                           PowerDefinition, Resource, Target, UsePotion,
                           new_game, step)


SLOW = PowerDefinition("test_slow", (), max_stacks=2,
                       incoming_normal_attack_damage_bonus_per_stack=1)
ATTACK = CardDefinition("test_attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    card_kind=CardKind.ATTACK)
SKILL = CardDefinition("test_damage_skill", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
    card_kind=CardKind.SKILL)
POTION = PotionDefinition("test_damage_potion", (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
ENEMY = EnemyDefinition("slow_enemy", 10, 0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 2, Target.ENEMY, power=SLOW),))
CARDS = {card.key: card for card in (ATTACK, SKILL)}


def test_attack_bonus_stacks_and_is_absorbed_by_enemy_block():
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY)
    state.hand = [ATTACK.key]
    state.enemy_block = 3
    played = step(state, PlayCard(0))
    assert played.enemy_power_stacks[SLOW.key] == 2
    assert (played.enemy_block, played.enemy_hp) == (0, 9)


def test_bonus_applies_to_attacks_and_not_skills_or_potions():
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY, potions=(POTION,))
    state.hand = [SKILL.key]
    skill = step(state, PlayCard(0))
    potion = step(state, UsePotion(0))
    assert skill.enemy_hp == 8
    assert potion.enemy_hp == 8


def test_bonus_combines_with_vulnerable_before_damage_reaches_hp():
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY)
    state.hand = [ATTACK.key]
    state.enemy_vulnerable = 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 2


def test_bonus_is_structured_as_enemy_hp_damage_input():
    tokens = mechanic_tokens(SLOW)
    assert any(token.kind == 106 and token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(1) for token in tokens)
