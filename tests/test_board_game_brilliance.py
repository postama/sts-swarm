import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import BRILLIANCE, CARDS


@pytest.mark.parametrize(("card", "miracles", "damage"), (
    (BRILLIANCE, 0, 0),
    (BRILLIANCE, 3, 6),
    (BRILLIANCE.upgraded(), 3, 9),
))
def test_brilliance_hits_once_per_stored_miracle(card, miracles, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = miracles
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (20 - damage, miracles)


def test_brilliance_counts_miracles_after_cost_payment():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [BRILLIANCE.key]
    state.energy = 0
    state.miracles = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (16, 2)


def test_brilliance_encoder_exposes_resource_hit_count_and_damage():
    for card, damage in ((BRILLIANCE, 2), (BRILLIANCE.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE_PER_RESOURCE
                   and token.resource == Resource.MIRACLES
                   and token.amount == pytest.approx(math.log1p(damage))
                   for token in tokens)
        assert any(token.kind == 86 and token.resource == Resource.MIRACLES
                   for token in tokens)
