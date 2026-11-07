from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DRAMATIC_ENTRANCE


def test_dramatic_entrance_first_turn_bonus_and_exhaust():
    for card, first_turn_damage in ((DRAMATIC_ENTRANCE, 3),
                                    (DRAMATIC_ENTRANCE.upgraded(), 5)):
        for turn, expected_damage in ((1, first_turn_damage), (2, 2)):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
            state.hand = [card.key]
            state.turn = turn
            pending = step(state, PlayCard(0))
            assert legal_actions(pending) == (ChooseEnemyTarget(0),)
            result = step(pending, ChooseEnemyTarget(0))
            assert result.enemy_hp == state.enemy_hp - expected_damage
            assert result.exhaust_pile == [card.key]
            assert result.energy == state.energy


def test_dramatic_entrance_encoder_marks_area_and_turn_bonus():
    base = next(t for t in mechanic_tokens(DRAMATIC_ENTRANCE) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(DRAMATIC_ENTRANCE.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.DEAL_DAMAGE
    assert base.target == upgraded.target == Target.CHOSEN_ENEMY_ROW
    assert base.resource == upgraded.resource == Resource.TURN_NUMBER
    assert upgraded.bonus_on_first_turn > base.bonus_on_first_turn


def test_upgraded_dramatic_entrance_hits_chosen_row_and_boss():
    card = DRAMATIC_ENTRANCE.upgraded()
    enemies = tuple(EnemyDefinition(f"dramatic-{index}", 8, 0)
                    for index in range(4))
    state = new_game(deck=(), cards=CARDS, enemies=enemies,
                     enemy_rows=(0, 1, 1, 2), boss_enemy_index=3)
    state.hand = [card.key]
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (
        ChooseEnemyTarget(0), ChooseEnemyTarget(1), ChooseEnemyTarget(3))
    result = step(pending, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in result.enemy_members] == [8, 3, 3, 3]
