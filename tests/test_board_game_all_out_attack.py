from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, DiscardCard, EffectType,
                           EnemyDefinition, PlayCard, Resource, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import ALL_OUT_ATTACK, CARDS


@pytest.mark.parametrize("key,damage", (("BGAllOutAttack", 2), ("BGAllOutAttack+", 3)))
def test_all_out_attack_damages_then_discards(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key, "BGStrike_G", "BGDefend_G"]
    targeting = step(state, PlayCard(0))
    assert (targeting.enemy_hp, targeting.pending_discard_count) == (10, 0)
    assert legal_actions(targeting) == (ChooseEnemyTarget(0),)
    pending = step(targeting, ChooseEnemyTarget(0))
    assert (pending.enemy_hp, pending.pending_discard_count) == (10 - damage, 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    after = step(pending, DiscardCard(1))
    assert (after.hand, after.discard_pile) == (["BGStrike_G"], [key, "BGDefend_G"])


def test_all_out_attack_is_registered_and_encodes_area_damage():
    assert CARDS[ALL_OUT_ATTACK.key] is ALL_OUT_ATTACK
    assert CARDS[ALL_OUT_ATTACK.upgrade.key] is ALL_OUT_ATTACK.upgrade
    for card in (ALL_OUT_ATTACK, ALL_OUT_ATTACK.upgrade):
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.DISCARD_CHOSEN_HAND]
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)


def test_all_out_attack_damages_chosen_row_and_boss_before_chosen_discard():
    for card, damage in ((ALL_OUT_ATTACK, 2),
                         (ALL_OUT_ATTACK.upgrade, 3)):
        enemies = tuple(EnemyDefinition(f"all-out-{index}", 8, 0)
                        for index in range(4))
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key, "BGDefend_G"]
        targeting = step(state, PlayCard(0))
        assert legal_actions(targeting) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        assert [enemy.hp for enemy in targeting.enemy_members] == [8] * 4
        assert targeting.pending_discard_count == 0
        pending = step(targeting, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in pending.enemy_members] == [
            8, 8 - damage, 8 - damage, 8 - damage]
        assert legal_actions(pending) == (DiscardCard(0),)
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.DISCARD_CHOSEN_HAND]
        assert effects[0].target == Target.CHOSEN_ENEMY_ROW
        assert effects[0].amount == log1p(damage)
        assert effects[1].resource == Resource.HAND_CARDS
