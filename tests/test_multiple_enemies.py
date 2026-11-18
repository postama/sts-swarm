"""Shared combat state for encounters with more than one enemy."""

import math

import pytest

from spire_rl.game import (CardDefinition, ChooseEnemyTarget, ChooseScryDiscards, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, PowerDefinition, Target,
                           Trigger, TriggeredEffect, legal_actions,
                           new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens


STRIKE = CardDefinition("multi_enemy_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))
POISON = CardDefinition("multi_enemy_test_poison", 1, (
    Effect(EffectType.APPLY_POISON, 2, Target.ENEMY),
))
TWO_TARGETS = CardDefinition("multi_enemy_test_two_targets", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    Effect(EffectType.DEAL_DAMAGE, 2, Target.OTHER_ENEMY),
))
AREA = CardDefinition("multi_enemy_test_area", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES),
))
ENEMIES = (EnemyDefinition("first", 3, 2), EnemyDefinition("second", 6, 4))


def encounter():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=ENEMIES,
                     player_hp=20)
    state.hand = [STRIKE.key]
    return state


def test_targeted_play_preserves_each_enemy_and_combat_continues():
    state = encounter()
    assert {action.enemy_index for action in legal_actions(state)
            if isinstance(action, PlayCard)} == {0, 1}
    result = step(state, PlayCard(0, enemy_index=0))
    assert result.enemy_hp == 0
    assert not result.terminal
    result.switch_enemy(1)
    assert result.enemy_hp == 6
    result.hand = [STRIKE.key]
    result = step(result, PlayCard(0, enemy_index=1))
    assert result.enemy_hp == 3
    assert state.enemy_hp == 3


def test_clone_keeps_enemy_states_independent():
    state = encounter()
    clone = state.clone()
    clone.switch_enemy(1)
    clone.enemy_block = 2
    clone.enemy_hp = 4
    clone.switch_enemy(0)
    state.switch_enemy(1)
    assert (state.enemy_hp, state.enemy_block) == (6, 0)
    clone.switch_enemy(1)
    assert (clone.enemy_hp, clone.enemy_block) == (4, 2)


def test_each_living_enemy_takes_its_turn():
    state = encounter()
    state.hand.clear()
    result = step(state, EndTurn())
    assert result.player_hp == 14
    assert result.turn == 2


def test_combat_ends_after_final_enemy_defeat():
    state = encounter()
    state.enemy_hp = 0
    state.switch_enemy(1)
    state.enemy_hp = 0
    assert state.terminal
    assert state.winner == "player"


def test_die_roll_selects_move_for_each_enemy():
    first = EnemyDefinition("first_die", 6, 0, moves=(
        EnemyMove("first_low", (1, 2, 3), (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
        EnemyMove("first_high", (4, 5, 6), (Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),)),
    ))
    second = EnemyDefinition("second_die", 6, 0, moves=(
        EnemyMove("second_low", (1, 2, 3), (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
        EnemyMove("second_high", (4, 5, 6), (Effect(EffectType.DEAL_DAMAGE, 4, Target.PLAYER),)),
    ))
    state = new_game(deck=(), enemies=(first, second), player_hp=20)
    roll = state.enemy_roll
    first_attack = state.enemy_attack
    state.switch_enemy(1)
    assert state.enemy_roll == roll
    assert state.enemy_attack == (3 if roll <= 3 else 4)
    state.switch_enemy(0)
    assert first_attack == (1 if roll <= 3 else 2)
    result = step(state, EndTurn())
    assert result.player_hp == 20 - first_attack - (3 if roll <= 3 else 4)


def test_poison_resolves_for_each_enemy_at_end_of_turn():
    state = encounter()
    state.hand.clear()
    state.enemy_poison = 2
    state.switch_enemy(1)
    state.enemy_poison = 3
    state.switch_enemy(0)
    result = step(state, EndTurn())
    assert result.enemy_hp == 1
    result.switch_enemy(1)
    assert result.enemy_hp == 3


def test_poison_trigger_reaches_nonprimary_enemy():
    state = new_game(deck=(), cards={POISON.key: POISON}, enemies=ENEMIES,
                     player_hp=20)
    state.hand = [POISON.key]
    poisoned = step(state, PlayCard(0, enemy_index=1))
    result = step(poisoned, EndTurn())
    result.switch_enemy(1)
    assert (result.enemy_hp, result.enemy_poison) == (4, 2)


def test_area_damage_hits_each_enemy_and_preserves_per_enemy_block():
    state = new_game(deck=(), cards={AREA.key: AREA}, enemies=ENEMIES,
                     player_hp=20)
    state.hand = [AREA.key]
    state.switch_enemy(1)
    state.enemy_block = 1
    state.switch_enemy(0)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 1
    result.switch_enemy(1)
    assert (result.enemy_hp, result.enemy_block) == (5, 0)


def test_area_debuff_applies_to_chosen_row():
    from spire_rl.game.content.board_game.cards.crippling_cloud import CARD as CLOUD

    state = new_game(deck=(), cards={CLOUD.key: CLOUD}, enemies=ENEMIES,
                     enemy_rows=(0, 1),
                     player_hp=20)
    state.hand = [CLOUD.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    result = step(pending, ChooseEnemyTarget(1))
    first = (result.enemy_poison, result.enemy_weak)
    result.switch_enemy(1)
    assert first == (0, 0)
    assert (result.enemy_poison, result.enemy_weak) == (1, 1)


def test_optional_other_enemy_uses_same_damage_and_has_distinct_model_target():
    state = new_game(deck=(), cards={TWO_TARGETS.key: TWO_TARGETS},
                     enemies=ENEMIES, player_hp=20)
    state.hand = [TWO_TARGETS.key]
    state.switch_enemy(1)
    state.enemy_block = 1
    state.switch_enemy(0)
    plays = {action for action in legal_actions(state)
             if isinstance(action, PlayCard)}
    assert plays == {PlayCard(0, enemy_index=0),
                     PlayCard(0, enemy_index=0, other_enemy_index=1),
                     PlayCard(0, enemy_index=1),
                     PlayCard(0, enemy_index=1, other_enemy_index=0)}
    result = step(state, PlayCard(0, enemy_index=0, other_enemy_index=1))
    assert result.enemy_hp == 1
    result.switch_enemy(1)
    assert (result.enemy_hp, result.enemy_block) == (5, 0)
    passed = step(state, PlayCard(0, enemy_index=0))
    passed.switch_enemy(1)
    assert (passed.enemy_hp, passed.enemy_block) == (6, 1)
    damage_tokens = [token for token in mechanic_tokens(TWO_TARGETS)
                     if token.effect_type == EffectType.DEAL_DAMAGE]
    assert {(token.target, token.amount) for token in damage_tokens} == {
        (Target.ENEMY, math.log1p(2)),
        (Target.OTHER_ENEMY, math.log1p(2)),
    }
    assert SemanticEntityEncoder()(TWO_TARGETS).shape == (64,)
    with pytest.raises(ValueError, match="other-enemy target"):
        Effect(EffectType.APPLY_POISON, 1, Target.OTHER_ENEMY)


def test_other_enemy_remains_available_after_first_target_defeated():
    enemies = (EnemyDefinition("low_hp", 2, 0), ENEMIES[1])
    state = new_game(deck=(), cards={TWO_TARGETS.key: TWO_TARGETS},
                     enemies=enemies)
    state.hand = [TWO_TARGETS.key]
    result = step(state, PlayCard(0, enemy_index=0, other_enemy_index=1))
    assert result.enemy_hp == 0
    result.switch_enemy(1)
    assert result.enemy_hp == 4


def test_other_enemy_damage_uses_its_own_vulnerability():
    enemies = (EnemyDefinition("first_tough", 8, 0),
               EnemyDefinition("second_tough", 8, 0))
    state = new_game(deck=(), cards={TWO_TARGETS.key: TWO_TARGETS},
                     enemies=enemies)
    state.hand = [TWO_TARGETS.key]
    state.enemy_vulnerable = 1
    state.switch_enemy(1)
    state.enemy_vulnerable = 1
    state.switch_enemy(0)
    result = step(state, PlayCard(0, enemy_index=0, other_enemy_index=1))
    assert (result.enemy_hp, result.enemy_vulnerable) == (4, 0)
    result.switch_enemy(1)
    assert (result.enemy_hp, result.enemy_vulnerable) == (4, 0)


@pytest.mark.parametrize("other_enemy_index,expected_hp,expected_vulnerable",
                         [(None, 6, 1), (1, 3, 0)])
def test_optional_second_hit_keeps_its_target_across_a_choice(
        other_enemy_index, expected_hp, expected_vulnerable):
    card = CardDefinition("hit-inspect-hit", 1, (
        TWO_TARGETS.effects[0],
        Effect(EffectType.SCRY, 1, Target.SELF),
        TWO_TARGETS.effects[1],
    ))
    state = new_game(deck=(), cards={card.key: card}, enemies=ENEMIES)
    state.hand = [card.key]
    state.draw_pile = [card.key]
    state.enemy_members[1].vulnerable = 1
    state.enemy_members[1].block = 1

    pending = step(state, PlayCard(0, other_enemy_index=other_enemy_index))
    assert [enemy.hp for enemy in pending.enemy_members] == [1, 6]
    resolved = step(pending, ChooseScryDiscards(()))
    assert [enemy.hp for enemy in resolved.enemy_members] == [1, expected_hp]
    assert resolved.enemy_members[1].vulnerable == expected_vulnerable


def test_weak_applies_to_both_hits_when_a_choice_splits_an_attack():
    card = CardDefinition("hit-inspect-hit-same-enemy", 1, (
        TWO_TARGETS.effects[0],
        Effect(EffectType.SCRY, 1, Target.SELF),
        TWO_TARGETS.effects[0],
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [card.key]
    state.player_weak = 1

    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.player_weak) == (9, 1)
    resolved = step(pending, ChooseScryDiscards(()))
    assert (resolved.enemy_hp, resolved.player_weak) == (8, 0)


@pytest.mark.parametrize("hit_before_choice", [False, True])
def test_vulnerable_is_spent_once_after_the_last_hit_of_a_paused_attack(
        hit_before_choice):
    damage = TWO_TARGETS.effects[0]
    opening = (damage,) if hit_before_choice else ()
    card = CardDefinition("inspect-and-hit", 1, (
        *opening, Effect(EffectType.SCRY, 1, Target.SELF), damage,
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [card.key]
    state.enemy_vulnerable = 1

    pending = step(state, PlayCard(0))
    assert pending.enemy_vulnerable == 1
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.enemy_hp == (2 if hit_before_choice else 6)
    assert resolved.enemy_vulnerable == 0


@pytest.mark.parametrize("pause_between_hits", [False, True])
def test_area_attack_spends_each_hit_enemys_vulnerable_once(pause_between_hits):
    damage = AREA.effects[0]
    pause = (Effect(EffectType.SCRY, 1, Target.SELF),) if pause_between_hits else ()
    card = CardDefinition("repeat-area-hit", 0, (damage, *pause, damage))
    enemies = tuple(EnemyDefinition(f"target-{i}", 10, 0) for i in range(3))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]
    state.draw_pile = [card.key]
    state.enemy_members[1].vulnerable = 1
    state.enemy_members[2].vulnerable = 2

    result = step(state, PlayCard(0))
    if pause_between_hits:
        result = step(result, ChooseScryDiscards(()))
    assert [enemy.hp for enemy in result.enemy_members] == [6, 2, 2]
    assert [enemy.vulnerable for enemy in result.enemy_members] == [0, 0, 1]


@pytest.mark.parametrize("inspect", [False, True])
def test_optional_second_hit_reaction_pauses_later_card_effects(inspect):
    reaction = PowerDefinition("react-to-damage", (), (
        TriggeredEffect(Trigger.ENEMY_DAMAGE_HP_LOST, 1.0, (
            Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY),
        )),
    ))
    enemies = (ENEMIES[0], EnemyDefinition("reacting", 6, 0, prebattle_effects=(
        Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=reaction),
    )))
    pause = (Effect(EffectType.SCRY, 1, Target.SELF),) if inspect else ()
    card = CardDefinition("hit-and-block", 0, (
        TWO_TARGETS.effects[0], *pause, TWO_TARGETS.effects[1],
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]
    state.draw_pile = [card.key]

    pending = step(state, PlayCard(0, other_enemy_index=1))
    if inspect:
        pending = step(pending, ChooseScryDiscards(()))
    assert pending.block == 0
    assert ChooseEnemyTarget(0) in legal_actions(pending)
    resolved = step(pending, ChooseEnemyTarget(0))
    assert resolved.enemy_weak == 1
    assert resolved.block == 3


def test_area_fumes_counter_applies_to_both_enemies():
    state = encounter()
    state.hand.clear()
    state.noxious_fumes_single = 1
    state.noxious_fumes_area = 2
    result = step(state, EndTurn())
    assert result.enemy_poison == 3
    result.switch_enemy(1)
    assert result.enemy_poison == 2
