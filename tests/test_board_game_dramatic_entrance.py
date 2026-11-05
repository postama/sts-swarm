from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DRAMATIC_ENTRANCE


def test_dramatic_entrance_first_turn_bonus_and_exhaust():
    for card, first_turn_damage in ((DRAMATIC_ENTRANCE, 3),
                                    (DRAMATIC_ENTRANCE.upgraded(), 5)):
        for turn, expected_damage in ((1, first_turn_damage), (2, 2)):
            state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
            state.hand = [card.key]
            state.turn = turn
            result = step(state, PlayCard(0))
            assert result.enemy_hp == state.enemy_hp - expected_damage
            assert result.exhaust_pile == [card.key]
            assert result.energy == state.energy


def test_dramatic_entrance_encoder_marks_area_and_turn_bonus():
    base = next(t for t in mechanic_tokens(DRAMATIC_ENTRANCE) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(DRAMATIC_ENTRANCE.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.DEAL_DAMAGE
    assert base.target == upgraded.target == Target.ALL_ENEMIES
    assert base.resource == upgraded.resource == Resource.TURN_NUMBER
    assert upgraded.bonus_on_first_turn > base.bonus_on_first_turn


def test_upgraded_dramatic_entrance_first_turn_bonus_hits_each_enemy():
    card = DRAMATIC_ENTRANCE.upgraded()
    state = new_game(deck=(), cards=CARDS,
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.hand = [card.key]
    result = step(state, PlayCard(0))
    assert [enemy.hp for enemy in result.enemy_members] == [3, 3]
