"""The board-game area symbol includes the Boss outside the chosen row."""

import pytest

from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect,
                           EffectType, EnemyDefinition, OrbDefinition, PlayCard, RoomKind,
                           Target, begin_combat, draw_next_encounter,
                           enter_room, legal_actions, new_game, new_run, step)
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game.definitions import Resource


ROW_HIT = CardDefinition("row-hit", 1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY_ROW),
))
TEST_ORB = OrbDefinition("row-test-orb", (), ())
ROW_ORB_HITS = CardDefinition("row-orb-hits", 1, (
    Effect(EffectType.DEAL_DAMAGE_PER_ORB, 2, Target.CHOSEN_ENEMY_ROW,
           orb=TEST_ORB, snapshot_before_effects=True,
           zero_hit_attack_status=True),
))
X_ROW_HIT = CardDefinition("x-row-hit", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
           x_repeat_per_energy=1),
))
ROW_POISON_WEAK = CardDefinition("row-poison-weak", 1, (
    Effect(EffectType.APPLY_POISON, 2, Target.CHOSEN_ENEMY_ROW),
    Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY_ROW,
           reuse_previous_row_target=True),
))
ENEMIES = tuple(EnemyDefinition(f"enemy-{index}", 6, 0) for index in range(4))


def test_chosen_row_hits_its_enemies_and_boss_in_another_row_once():
    state = new_game(deck=(), cards={ROW_HIT.key: ROW_HIT},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3)
    state.hand = [ROW_HIT.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert chosen.boss_enemy_index == 3
    assert [member.hp for member in chosen.enemy_members] == [6, 4, 4, 4]
    assert [member.hp for member in state.enemy_members] == [6, 6, 6, 6]


def test_boss_in_chosen_row_is_hit_once():
    state = new_game(deck=(), cards={ROW_HIT.key: ROW_HIT},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 1),
                     boss_enemy_index=3)
    state.hand = [ROW_HIT.key]
    chosen = step(step(state, PlayCard(0)), ChooseEnemyTarget(1))
    assert [member.hp for member in chosen.enemy_members] == [6, 4, 4, 4]


def test_chosen_row_damage_is_an_attack_with_strength_and_enemy_block():
    assert ROW_HIT.is_attack
    state = new_game(deck=(), cards={ROW_HIT.key: ROW_HIT},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3)
    state.hand = [ROW_HIT.key]
    state.player_strength = 1
    state.switch_enemy(1)
    state.enemy_block = 1
    state.switch_enemy(0)
    chosen = step(step(state, PlayCard(0)), ChooseEnemyTarget(1))
    assert [member.hp for member in chosen.enemy_members] == [6, 4, 3, 3]
    assert chosen.enemy_members[1].block == 0


def test_orb_scaled_row_attack_chooses_once_and_preserves_separate_hits():
    state = new_game(deck=(), cards={ROW_ORB_HITS.key: ROW_ORB_HITS},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3, orb_slots=2)
    state.hand = [ROW_ORB_HITS.key]
    state.orbs = [TEST_ORB, TEST_ORB]
    state.enemy_members[1].block = 1
    state.enemy_members[1].vulnerable = 1
    state.enemy_members[3].vulnerable = 1
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [6, 0, 2, 0]
    assert [enemy.block for enemy in chosen.enemy_members] == [0, 0, 0, 0]
    assert [enemy.vulnerable for enemy in chosen.enemy_members] == [0, 0, 0, 0]
    assert any(token.effect_type == EffectType.DEAL_DAMAGE_PER_ORB
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.resource == Resource.ORBS_IN_PLAY
               for token in mechanic_tokens(ROW_ORB_HITS))


def test_orb_scaled_row_attack_keeps_weak_until_after_choice():
    state = new_game(deck=(), cards={ROW_ORB_HITS.key: ROW_ORB_HITS},
                     enemy_hp=10, orb_slots=2)
    state.hand = [ROW_ORB_HITS.key]
    state.orbs = [TEST_ORB, TEST_ORB]
    state.player_weak = 1
    pending = step(state, PlayCard(0))
    assert pending.player_weak == 1
    chosen = step(pending, ChooseEnemyTarget(0))
    assert chosen.enemy_hp == 8
    assert chosen.player_weak == 0


def test_chosen_row_attack_retains_x_energy_across_target_choice():
    state = new_game(deck=(), cards={X_ROW_HIT.key: X_ROW_HIT},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3)
    state.hand = [X_ROW_HIT.key]
    state.enemy_members[1].block = 1
    pending = step(state, PlayCard(0, x_energy=2))
    assert len(pending.pending_enemy_target_effects) == 1
    assert pending.pending_enemy_target_effects[0].x_energy == 2
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [6, 5, 4, 4]
    assert chosen.energy == 1


def test_chosen_row_damage_keeps_each_enemys_starting_damage_snapshot():
    card = CardDefinition("strength-then-row-hits", 1, (
        Effect(EffectType.GAIN_STRENGTH, 2, Target.SELF),
        *ROW_ORB_HITS.effects,
    ))
    state = new_game(deck=(), cards={card.key: card},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2))
    state.hand = [card.key]
    state.orbs = [TEST_ORB]
    state.enemy_members[1].vulnerable = 1
    state.enemy_members[2].block = 1

    pending = step(state, PlayCard(0))
    assert pending.player_strength == 2
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [6, 2, 5, 6]
    assert chosen.enemy_members[2].block == 0


def test_zero_x_chosen_row_attack_consumes_status_after_choice():
    state = new_game(deck=(), cards={X_ROW_HIT.key: X_ROW_HIT},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3)
    state.hand = [X_ROW_HIT.key]
    state.player_weak = 1
    state.enemy_members[1].vulnerable = 1
    state.enemy_members[3].vulnerable = 1
    pending = step(state, PlayCard(0, x_energy=0))
    assert pending.player_weak == 1
    assert len(pending.pending_enemy_target_effects) == 1
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in chosen.enemy_members] == [6] * 4
    assert [enemy.vulnerable for enemy in chosen.enemy_members] == [0] * 4
    assert chosen.player_weak == 0


def test_card_effects_reuse_one_chosen_row_for_poison_then_weak():
    state = new_game(deck=(), cards={ROW_POISON_WEAK.key: ROW_POISON_WEAK},
                     enemies=ENEMIES, enemy_rows=(0, 1, 1, 2),
                     boss_enemy_index=3)
    state.hand = [ROW_POISON_WEAK.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert not chosen.pending_enemy_target_effects
    assert [(enemy.poison, enemy.weak) for enemy in chosen.enemy_members] == [
        (0, 0), (2, 1), (2, 1), (2, 1)]
    assert [(enemy.poison, enemy.weak) for enemy in state.enemy_members] == [(0, 0)] * 4
    assert any(token.kind == 314 and token.target == Target.CHOSEN_ENEMY_ROW
               and token.resource == Resource.ENEMY_ROW
               for token in mechanic_tokens(ROW_POISON_WEAK))


def test_reused_row_target_requires_a_preceding_chosen_row_effect():
    with pytest.raises(ValueError, match="preceding row"):
        CardDefinition("invalid-reused-row", 1, (
            Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY_ROW,
                   reuse_previous_row_target=True),))


def test_boss_marker_must_name_an_enemy():
    with pytest.raises(ValueError, match="Boss index"):
        new_game(enemies=ENEMIES, boss_enemy_index=4)


@pytest.mark.parametrize("effect_type,attribute", (
    (EffectType.APPLY_WEAK, "weak"),
    (EffectType.APPLY_VULNERABLE, "vulnerable"),
))
def test_chosen_row_enemy_token_reaches_row_and_boss(effect_type, attribute):
    card = CardDefinition(f"row-{attribute}", 1, (
        Effect(effect_type, 1, Target.CHOSEN_ENEMY_ROW),))
    state = new_game(deck=(), cards={card.key: card}, enemies=ENEMIES,
                     enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
    state.hand = [card.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    chosen = step(pending, ChooseEnemyTarget(1))
    assert [getattr(enemy, attribute) for enemy in chosen.enemy_members] == [
        0, 1, 1, 1]
    assert [getattr(enemy, attribute) for enemy in state.enemy_members] == [0] * 4
    assert any(token.effect_type == effect_type
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.resource == (Resource.ENEMY_WEAK
                                      if effect_type == EffectType.APPLY_WEAK
                                      else Resource.ENEMY_VULNERABLE)
               for token in mechanic_tokens(card))


@pytest.mark.parametrize("effect_type,attribute", (
    (EffectType.APPLY_WEAK, "weak"),
    (EffectType.APPLY_VULNERABLE, "vulnerable"),
))
def test_chosen_row_enemy_token_resolves_in_solo_combat(effect_type, attribute):
    card = CardDefinition(f"solo-row-{attribute}", 1, (
        Effect(effect_type, 1, Target.CHOSEN_ENEMY_ROW),))
    state = new_game(deck=(), cards={card.key: card})
    state.hand = [card.key]
    chosen = step(step(state, PlayCard(0)), ChooseEnemyTarget(0))
    assert getattr(chosen, f"enemy_{attribute}") == 1


def test_boss_room_marks_primary_enemy_for_row_effects():
    run = enter_room(new_run((), {}, player_hp=20), RoomKind.BOSS)
    drawn, encounter = draw_next_encounter(run, RoomKind.BOSS)
    combat = begin_combat(drawn, encounter)
    assert combat.boss_enemy_index == 0
