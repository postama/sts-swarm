import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, REACH_HEAVEN
from spire_rl.game.content.board_game.relics import MIRACLES


@pytest.mark.parametrize(("card", "miracles", "damage"), (
    (REACH_HEAVEN, 0, 2),
    (REACH_HEAVEN, 3, 5),
    (REACH_HEAVEN.upgraded(), 3, 8),
))
def test_reach_heaven_scales_damage_from_stored_miracles(card, miracles, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = miracles
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (20 - damage, miracles)


def test_reach_heaven_uses_pre_payment_miracle_count():
    state = new_game(deck=(), cards=CARDS, relics=(MIRACLES,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [REACH_HEAVEN.key]
    state.energy = 0
    state.miracles = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (16, 1)


def test_reach_heaven_encoder_exposes_miracle_coefficient():
    for card, coefficient in ((REACH_HEAVEN, 1), (REACH_HEAVEN.upgraded(), 2)):
        assert CARDS[card.key] is card
        assert any(token.kind == 85 and token.resource == Resource.MIRACLES
                   and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.amount == pytest.approx(math.log1p(coefficient))
                   for token in mechanic_tokens(card))
