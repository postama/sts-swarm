import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STREAMLINE


@pytest.mark.parametrize("upgraded,damage", ((False, 3), (True, 4)))
def test_streamline_discounts_attack_for_powers_in_play(upgraded, damage):
    card = STREAMLINE.upgraded() if upgraded else STREAMLINE
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.energy = 1
    assert PlayCard(0) not in legal_actions(state)
    state.active_powers = ["active-power"]
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, state.enemy_hp - damage)


def test_streamline_does_not_discount_for_expired_power():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [STREAMLINE.key]
    state.energy = 1
    state.powers_played_this_combat = 1
    assert PlayCard(0) not in legal_actions(state)


def test_streamline_encoder_has_separate_damage_and_cost_rule():
    tokens = mechanic_tokens(STREAMLINE)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and
               token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 55 and
               token.resource == Resource.PLAYER_POWERS_IN_PLAY
               for token in tokens)
