from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, NEUTRALIZE, TERROR


def test_terror_applies_vulnerable_and_exhausts():
    state = new_game(deck=(TERROR.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_vulnerable, result.energy) == (1, 2)
    assert result.exhaust_pile == [TERROR.key]


def test_upgraded_terror_returns_to_discard():
    upgraded = TERROR.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert result.enemy_vulnerable == 1
    assert result.discard_pile == [upgraded.key]
    assert result.exhaust_pile == []


def test_terror_vulnerable_affects_only_the_chosen_enemy_and_is_encoded():
    for card in (TERROR, TERROR.upgrade):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key, NEUTRALIZE.key, NEUTRALIZE.key]
        applied = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.vulnerable for enemy in applied.enemy_members] == [0, 1]

        first_attack = step(applied, PlayCard(0, enemy_index=0))
        assert [enemy.hp for enemy in first_attack.enemy_members] == [9, 10]
        second_attack = step(first_attack, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in second_attack.enemy_members] == [9, 8]
        assert [enemy.vulnerable for enemy in second_attack.enemy_members] == [0, 0]

        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_VULNERABLE and
                   token.target == Target.ENEMY and
                   token.resource == Resource.ENEMY_VULNERABLE and
                   token.amount == log1p(1) for token in tokens)
    assert any(token.kind == 7 for token in mechanic_tokens(TERROR))
    assert all(token.kind != 7 for token in mechanic_tokens(TERROR.upgrade))
