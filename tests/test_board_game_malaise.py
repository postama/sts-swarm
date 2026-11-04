"""Malaise applies Weak and Poison for each X Energy and then Exhausts."""

import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Target,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, MALAISE


def _state(card_key: str):
    return new_game(deck=(card_key,), cards=CARDS, hand_size=1,
                    enemy_hp=20, enemy_attack=0)


def test_malaise_x_energy_applies_both_tokens_and_exhausts():
    state = _state(MALAISE.key)
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    result = step(state, PlayCard(0, x_energy=2))
    assert (result.enemy_weak, result.enemy_poison, result.energy) == (2, 2, 1)
    assert result.exhaust_pile == [MALAISE.key]
    assert (state.enemy_weak, state.enemy_poison) == (0, 0)


def test_malaise_upgrade_grants_one_extra_token_at_zero_energy():
    upgraded = MALAISE.upgrade
    assert upgraded is not None and CARDS[upgraded.key] is upgraded
    state = _state(upgraded.key)
    result = step(state, PlayCard(0, x_energy=0))
    assert (result.enemy_weak, result.enemy_poison, result.energy) == (1, 1, 3)
    assert result.exhaust_pile == [upgraded.key]


def test_malaise_respects_weak_cap_but_still_adds_poison():
    state = _state(MALAISE.key)
    state.enemy_weak = 2
    result = step(state, PlayCard(0, x_energy=3))
    assert (result.enemy_weak, result.enemy_poison) == (3, 3)


def test_malaise_weak_and_poison_change_next_enemy_turn():
    state = new_game(deck=(MALAISE.key,), cards=CARDS, hand_size=1,
                     enemy_hp=20, enemy_attack=4, player_hp=10)
    applied = step(state, PlayCard(0, x_energy=2))
    after_turn = step(applied, EndTurn())
    assert after_turn.enemy_hp == 18
    assert after_turn.player_hp == 7
    assert after_turn.enemy_weak == 1


def test_malaise_encoder_distinguishes_statuses_x_and_upgrade():
    for card, amount in ((MALAISE, 0), (MALAISE.upgrade, 1)):
        assert card is not None
        tokens = mechanic_tokens(card)
        for effect_type in (EffectType.APPLY_WEAK, EffectType.APPLY_POISON):
            assert any(token.effect_type == effect_type
                       and token.target == Target.ENEMY
                       and token.amount == math.log1p(amount)
                       and token.x_amount_per_energy == math.log1p(1)
                       for token in tokens)
        assert SemanticEntityEncoder()(card).shape == (64,)
