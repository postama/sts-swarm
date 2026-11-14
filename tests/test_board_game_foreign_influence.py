import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FOREIGN_INFLUENCE


@pytest.mark.parametrize(("card", "damage"), (
    (FOREIGN_INFLUENCE, 3), (FOREIGN_INFLUENCE.upgraded(), 4),
))
def test_foreign_influence_damage_branch_and_model_input(card, damage):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (30 - damage, 1)
    token = next(token for token in mechanic_tokens(card)
                 if token.effect_type == EffectType.DEAL_DAMAGE)
    assert (token.target, token.resource, token.amount) == (
        Target.ENEMY, Resource.ENEMY_HP, pytest.approx(math.log1p(damage)))
