from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EnemyDefinition, PlayCard,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, WHIRLWIND
from spire_rl.game.definitions import EffectType, Target


def test_whirlwind_x_and_upgrade_add_one_separate_area_hit():
    for card, hit_count in ((WHIRLWIND, 2), (WHIRLWIND.upgrade, 3)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=10)
        state.enemy_block = 1
        pending = step(state, PlayCard(0, x_energy=2))
        assert legal_actions(pending) == (ChooseEnemyTarget(0),)
        after = step(pending, ChooseEnemyTarget(0))
        assert (after.enemy_hp, after.enemy_block, after.energy) == (
            10 - (hit_count - 1), 0, 1)


def test_whirlwind_zero_hit_consumes_attack_statuses():
    state = new_game(deck=(WHIRLWIND.key,), cards={WHIRLWIND.key: WHIRLWIND},
                     hand_size=1, enemy_hp=10)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    after = step(step(state, PlayCard(0, x_energy=0)), ChooseEnemyTarget(0))
    assert (after.enemy_hp, after.player_weak, after.enemy_vulnerable) == (10, 0, 0)


def test_whirlwind_area_target_and_x_bonus_are_encoded():
    upgraded = WHIRLWIND.upgrade
    assert upgraded is not None
    tokens = mechanic_tokens(upgraded)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY_ROW
               and token.x_repeat_per_energy > 0 and token.x_bonus_repeats > 0
               for token in tokens)


def test_whirlwind_uses_one_row_choice_for_all_x_hits_and_boss():
    enemies = tuple(EnemyDefinition(f"whirlwind-{index}", 6, 0)
                    for index in range(4))
    for card, hits in ((WHIRLWIND, 2), (WHIRLWIND.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        state.enemy_members[1].block = 1
        pending = step(state, PlayCard(0, x_energy=2))
        assert len(pending.pending_enemy_target_effects) == 1
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        chosen = step(pending, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in chosen.enemy_members] == [
            6, 6 - hits + 1, 6 - hits, 6 - hits]
        assert chosen.energy == 1
