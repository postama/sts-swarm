import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import BLUDGEON, CARDS


@pytest.mark.parametrize(("card", "damage"), (
    (BLUDGEON, 7), (BLUDGEON.upgraded(), 10),
))
def test_bludgeon_spends_three_energy_and_deals_source_damage(card, damage):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (30 - damage, 0)


def test_bludgeon_variants_encode_damage_magnitude():
    for card, damage in ((BLUDGEON, 7), (BLUDGEON.upgraded(), 10)):
        assert CARDS[card.key] is card
        assert any(token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(damage)
                   for token in mechanic_tokens(card))
