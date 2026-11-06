import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, JUDGMENT
from spire_rl.game.content.board_game.powers import INTANGIBLE_ENEMY


@pytest.mark.parametrize(("card", "hp", "expected_hp"), (
    (JUDGMENT, 7, 0),
    (JUDGMENT, 8, 8),
    (JUDGMENT.upgraded(), 8, 0),
    (JUDGMENT.upgraded(), 9, 9),
))
def test_judgment_checks_base_and_upgraded_hp_threshold(card, hp, expected_hp):
    state = new_game(deck=(card.key,), cards=CARDS, enemy_hp=hp,
                     enemy_attack=0, hand_size=1)
    state.enemy_block = 20
    played = step(state, PlayCard(0))
    assert played.enemy_hp == expected_hp
    assert played.enemy_block == 20


def test_judgment_base_is_ethereal_and_upgrade_retains():
    base = new_game(deck=(JUDGMENT.key,), cards=CARDS,
                    enemy_hp=10, enemy_attack=0, hand_size=1)
    after_base = step(base, EndTurn())
    assert JUDGMENT.key in after_base.exhaust_pile
    assert JUDGMENT.key not in after_base.hand

    upgraded = JUDGMENT.upgraded()
    plus = new_game(deck=(upgraded.key,), cards=CARDS,
                    enemy_hp=10, enemy_attack=0, hand_size=1)
    after_plus = step(plus, EndTurn())
    assert after_plus.hand == [upgraded.key]
    assert upgraded.key not in after_plus.exhaust_pile


def test_judgment_defeats_intangible_enemy_at_threshold():
    enemy = EnemyDefinition("intangible-judgment-target", 7, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                       Target.ENEMY,
                                                       power=INTANGIBLE_ENEMY),))
    state = new_game(deck=(JUDGMENT.key,), cards=CARDS,
                     enemy=enemy, hand_size=1)
    assert state.enemy_power_stacks[INTANGIBLE_ENEMY.key] == 1
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 0


def test_judgment_variants_and_thresholds_are_encoded():
    assert CARDS[JUDGMENT.key] is JUDGMENT
    assert CARDS[JUDGMENT.upgraded().key] is JUDGMENT.upgraded()
    for card, threshold in ((JUDGMENT, 7), (JUDGMENT.upgraded(), 8)):
        assert any(token.effect_type == EffectType.DEFEAT_ENEMY_IF_HP_AT_MOST
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(threshold)
                   for token in mechanic_tokens(card))
