import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, PlayCard, Resource,
                           Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, ENVENOM
from spire_rl.game.content.board_game.potions import CUNNING_POTION
from spire_rl.game.content.board_game.powers import ENVENOM as ENVENOM_POWER


@pytest.mark.parametrize("key,cost", (("BGEnvenom", 3), ("BGEnvenom+", 2)))
def test_envenom_card_grants_poison_on_later_normal_attacks(key, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key, "BGSlice"]
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[ENVENOM_POWER.key]) == (
        state.energy - cost, 1)
    attacked = step(powered, PlayCard(0))
    assert (attacked.enemy_hp, attacked.enemy_poison) == (19, 1)


def test_envenom_card_registered_and_encodes_poison_trigger():
    assert CARDS[ENVENOM.key] is ENVENOM
    assert CARDS[ENVENOM.upgrade.key] is ENVENOM.upgrade
    for card in (ENVENOM, ENVENOM.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.PLAYER_NORMAL_ATTACK for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POISON and
                   token.resource == Resource.ENEMY_POISON for token in tokens)


@pytest.mark.parametrize("key,hits", (("BGDaggerSpray", 2), ("BGDaggerSpray+", 3)))
def test_envenom_poison_applies_per_dagger_spray_hit(key, hits):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = ["BGEnvenom+", key]
    after_power = step(state, PlayCard(0))
    after_attack = step(step(after_power, PlayCard(0)), ChooseEnemyTarget(0))
    assert (after_attack.enemy_hp, after_attack.enemy_poison) == (20 - hits, hits)


def test_envenom_poison_applies_to_each_cunning_potion_shiv():
    state = new_game(deck=(), cards=CARDS, potions=(CUNNING_POTION,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = ["BGEnvenom"]
    after_power = step(state, PlayCard(0))
    after_potion = step(after_power, UsePotion(0))
    for _ in range(3):
        after_potion = step(after_potion, ChooseEnemyTarget(0))
    assert (after_potion.enemy_hp, after_potion.enemy_poison) == (17, 3)


def test_envenom_upgrade_changes_cost_not_power_strength():
    for card, cost in ((ENVENOM, 3), (ENVENOM.upgrade, 2)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        result = step(state, PlayCard(0))
        assert (result.energy, result.power_stacks[ENVENOM_POWER.key]) == (
            state.energy - cost, 1)
        assert card.key in result.active_powers

        effect = next(token for token in mechanic_tokens(card)
                      if token.kind == 5 and token.effect_type == EffectType.APPLY_POWER)
        assert effect.amount == log1p(1)
