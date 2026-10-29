import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseEnemyTarget, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Target, Trigger, UsePower,
                           legal_actions, new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.cards import CARDS, COMBUST
from spire_rl.game.content.board_game.powers import COMBUST as COMBUST_POWER


@pytest.mark.parametrize("card,damage", ((COMBUST, 1), (COMBUST.upgrade, 2)))
def test_combust_grants_scaled_active_power(card, damage):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.POWER
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - 1
    assert powered.power_stacks[COMBUST_POWER.key] == damage
    assert powered.enemy_hp == 10
    assert powered.player_hp == state.player_hp
    assert UsePower(COMBUST_POWER.key) in legal_actions(powered)
    pending = step(powered, UsePower(COMBUST_POWER.key))
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    used = step(pending, ChooseEnemyTarget(0))
    assert used.enemy_hp == 10 - damage
    assert used.player_hp == state.player_hp
    assert UsePower(COMBUST_POWER.key) not in legal_actions(used)
    assert step(used, EndTurn()).enemy_hp == used.enemy_hp


def test_combust_card_variants_encode_power_stack_amount():
    for card, stacks in ((COMBUST, 1), (COMBUST.upgrade, 2)):
        assert card.cost == 1 and card.power
        token = next(token for token in mechanic_tokens(card)
                     if token.effect_type == EffectType.APPLY_POWER)
        assert token.target == Target.SELF
        assert token.amount == math.log1p(stacks)


def test_combust_stacks_and_auto_activates_at_end_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [COMBUST.key, COMBUST.upgrade.key]
    twice = step(step(state, PlayCard(0)), PlayCard(0))
    assert twice.power_stacks[COMBUST_POWER.key] == 3
    pending = step(twice, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    after = step(pending, ChooseEnemyTarget(0))
    assert after.enemy_hp == 7
    assert UsePower(COMBUST_POWER.key) in legal_actions(after)
    tokens = mechanic_tokens(COMBUST)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.trigger == Trigger.POWER_ACTIVATE for token in tokens)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)


def test_combust_manual_and_auto_activation_choose_one_row():
    enemies = tuple(EnemyDefinition(f"combust-row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(deck=(), cards=CARDS, enemies=enemies,
                     enemy_rows=(0, 1, 1))
    state.hand = [COMBUST.key]
    powered = step(state, PlayCard(0))
    manual = step(powered, UsePower(COMBUST_POWER.key))
    assert legal_actions(manual) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    after_manual = step(manual, ChooseEnemyTarget(1))
    assert [member.hp for member in after_manual.enemy_members] == [5, 4, 4]
    assert [member.hp for member in step(after_manual, EndTurn()).enemy_members] == [5, 4, 4]

    auto = step(powered, EndTurn())
    assert legal_actions(auto) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    after_auto = step(auto, ChooseEnemyTarget(1))
    assert [member.hp for member in after_auto.enemy_members] == [5, 4, 4]


def test_combust_power_encodes_once_per_turn_row_damage_without_hp_loss():
    assert COMBUST_POWER.active_uses_per_turn == 1
    assert COMBUST_POWER.auto_activate_at_end_turn
    assert COMBUST_POWER.active_scales_with_stacks
    assert len(COMBUST_POWER.active_effects) == 1
    effect = COMBUST_POWER.active_effects[0]
    assert (effect.type, effect.target, effect.damage_kind) == (
        EffectType.DEAL_DAMAGE, Target.CHOSEN_ENEMY_ROW, DamageKind.THORNS)
    tokens = mechanic_tokens(COMBUST_POWER)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.damage_kind == DamageKind.THORNS
               for token in tokens)
    assert not any(token.effect_type == EffectType.LOSE_HP for token in tokens)
