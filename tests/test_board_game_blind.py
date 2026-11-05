from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import BLIND, CARDS


def test_blind_weakens_next_enemy_attack_and_exhausts():
    state = new_game(deck=(BLIND.key,), cards=CARDS, enemy_attack=2, hand_size=1)
    played = step(state, PlayCard(0))
    assert played.enemy_weak == 1
    assert played.exhaust_pile == [BLIND.key]
    result = step(played, EndTurn())
    assert result.player_hp == state.player_hp - 1


def test_upgraded_blind_applies_two_weak():
    upgraded = BLIND.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_weak == 2


def test_blind_targets_one_enemy_and_encodes_weak_quantity():
    for card, stacks in ((BLIND, 1), (BLIND.upgraded(), 2)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 8, 2), EnemyDefinition("second", 8, 2)))
        state.hand = [card.key]
        result = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.weak for enemy in result.enemy_members] == [0, stacks]
        assert result.exhaust_pile == [card.key]
        weak = next(t for t in mechanic_tokens(card)
                    if t.effect_type == EffectType.APPLY_WEAK)
        assert weak.target == Target.ENEMY
        assert weak.resource == Resource.ENEMY_WEAK
        assert weak.amount == log1p(stacks)
