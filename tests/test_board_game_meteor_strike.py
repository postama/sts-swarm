import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, METEOR_STRIKE


@pytest.mark.parametrize("upgraded,damage", ((False, 10), (True, 15)))
def test_meteor_strike_discount_and_damage(upgraded, damage):
    card = METEOR_STRIKE.upgraded() if upgraded else METEOR_STRIKE
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, enemy_hp=40)
    state.hand = [card.key]
    state.energy = 2
    assert PlayCard(0) not in legal_actions(state)
    state.active_powers = ["active-a", "active-b", "active-c"]
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, state.enemy_hp - damage)
    assert card.strike


def test_meteor_strike_discount_can_reach_zero():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, enemy_hp=40)
    state.hand = [METEOR_STRIKE.key]
    state.energy = 0
    state.active_powers = [f"active-{index}" for index in range(5)]
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, state.enemy_hp - 10)


def test_meteor_strike_does_not_count_powers_no_longer_in_play():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, enemy_hp=40)
    state.hand = [METEOR_STRIKE.key]
    state.energy = 2
    state.powers_played_this_combat = 3
    assert PlayCard(0) not in legal_actions(state)


def test_meteor_strike_encoder_keeps_strike_damage_and_discount():
    tokens = mechanic_tokens(METEOR_STRIKE)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and
               token.amount == math.log1p(10) for token in tokens)
    assert any(token.kind == 55 and
               token.resource == Resource.PLAYER_POWERS_IN_PLAY for token in tokens)
    assert any(token.kind == 15 for token in tokens)
