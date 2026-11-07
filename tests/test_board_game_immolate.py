import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EnemyDefinition, PlayCard,
                           Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, IMMOLATE
from spire_rl.game.definitions import EffectType, Target


def test_immolate_and_upgrade_damage_then_generate_two_dazed():
    for card, damage in ((IMMOLATE, 5), (IMMOLATE.upgrade, 7)):
        assert CARDS[card.key] is card
        state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                         enemy_hp=10)
        pending = step(state, PlayCard(0))
        assert pending.draw_pile == []
        assert pending.enemy_hp == 10
        assert legal_actions(pending) == (ChooseEnemyTarget(0),)
        after = step(pending, ChooseEnemyTarget(0))
        assert (after.enemy_hp, after.draw_pile, after.energy) == (
            10 - damage, ["BGDazed", "BGDazed"], 1)
        assert state.enemy_hp == 10


def test_immolate_area_damage_and_status_are_encoded():
    for card, damage in ((IMMOLATE, 5), (IMMOLATE.upgrade, 7)):
        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.ADD_TO_DRAW_TOP]
        assert effects[0].target == Target.CHOSEN_ENEMY_ROW
        assert effects[0].resource == Resource.ENEMY_HP
        assert effects[0].amount == math.log1p(damage)
        assert effects[1].resource == Resource.DRAW_PILE_CARDS
        assert effects[1].amount == math.log1p(2)


def test_immolate_hits_chosen_row_and_boss_then_adds_two_dazed_once():
    enemies = tuple(EnemyDefinition(f"immolate-{index}", 10, 0)
                    for index in range(4))
    for card, damage in ((IMMOLATE, 5), (IMMOLATE.upgrade, 7)):
        state = new_game(deck=(), cards=CARDS, enemies=enemies,
                         enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
        state.hand = [card.key]
        pending = step(state, PlayCard(0))
        assert [enemy.hp for enemy in pending.enemy_members] == [10] * 4
        assert pending.draw_pile == []
        assert legal_actions(pending) == (
            ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
        played = step(pending, ChooseEnemyTarget(1))
        assert [enemy.hp for enemy in played.enemy_members] == [
            10, 10 - damage, 10 - damage, 10 - damage]
        assert played.draw_pile == ["BGDazed", "BGDazed"]
