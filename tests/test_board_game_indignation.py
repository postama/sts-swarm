import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Stance, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, INDIGNATION


@pytest.mark.parametrize(("starting", "energy"), (
    (Stance.NEUTRAL, 2), (Stance.CALM, 4),
))
def test_indignation_enters_wrath_if_not_already_there(starting, energy):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [INDIGNATION.key]
    state.stance = starting
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.enemy_vulnerable) == (
        Stance.WRATH, energy, 0)


@pytest.mark.parametrize("card", (INDIGNATION, INDIGNATION.upgraded()))
def test_indignation_applies_vulnerable_in_existing_wrath(card):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.stance = Stance.WRATH
    played = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert (played.stance, played.energy, played.enemy_vulnerable) == (
        Stance.WRATH, 2, 1)


def test_indignation_upgrade_encodes_area_target_and_opposite_conditions():
    for card, target in ((INDIGNATION, Target.CHOSEN_ENEMY),
                         (INDIGNATION.upgraded(), Target.CHOSEN_ENEMY_ROW)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_VULNERABLE
                   and token.target == target
                   and token.resource == Resource.ENEMY_VULNERABLE
                   for token in tokens)
        assert any(token.kind == 72 and token.stance == Stance.WRATH for token in tokens)
        assert any(token.kind == 76 and token.stance == Stance.WRATH for token in tokens)


def test_indignation_in_wrath_chooses_enemy_or_upgraded_row_and_boss():
    enemies = tuple(EnemyDefinition(f"indignation-{index}", 10, 0)
                    for index in range(4))
    for card, expected in ((INDIGNATION, [0, 1, 0, 0]),
                           (INDIGNATION.upgrade, [0, 1, 1, 1])):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.stance = Stance.WRATH
        pending = step(state, PlayCard(0))
        assert [enemy.vulnerable for enemy in pending.enemy_members] == [0] * 4
        if card is INDIGNATION:
            assert legal_actions(pending) == tuple(
                ChooseEnemyTarget(index) for index in range(4))
        else:
            assert legal_actions(pending) == (
                ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert [enemy.vulnerable for enemy in chosen.enemy_members] == expected


def test_indignation_outside_wrath_enters_it_without_target_choice():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [INDIGNATION.upgrade.key]
    state.stance = Stance.CALM
    after = step(state, PlayCard(0))
    assert after.stance == Stance.WRATH
    assert not after.pending_enemy_target_effects
    assert [enemy.vulnerable for enemy in after.enemy_members] == [0, 0]
