import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SPOT_WEAKNESS


@pytest.mark.parametrize("roll,expected", [(1, 1), (3, 1), (4, 0), (6, 0)])
def test_spot_weakness_gains_strength_on_rolls_one_to_three(roll, expected):
    state = new_game(deck=(SPOT_WEAKNESS.key,), cards=CARDS, hand_size=1)
    state.hand = [SPOT_WEAKNESS.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.player_strength == expected
    assert result.energy == state.energy - 1


@pytest.mark.parametrize("roll,expected", [(1, 1), (3, 1), (4, 1), (5, 0), (6, 0)])
def test_upgraded_spot_weakness_extends_threshold_to_four(roll, expected):
    card = SPOT_WEAKNESS.upgraded()
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
    state.hand = [card.key]
    state.enemy_roll = roll
    result = step(state, PlayCard(0))
    assert result.player_strength == expected


def test_spot_weakness_encoder_preserves_threshold_magnitude():
    base = next(token for token in mechanic_tokens(SPOT_WEAKNESS) if token.effect_type)
    upgraded = next(token for token in mechanic_tokens(SPOT_WEAKNESS.upgraded())
                    if token.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.GAIN_STRENGTH
    assert base.target == upgraded.target == Target.ANY_PLAYER
    assert base.resource == upgraded.resource == Resource.PLAYER_STRENGTH
    assert base.amount == upgraded.amount == pytest.approx(math.log1p(1))
    assert base.enemy_roll_condition == upgraded.enemy_roll_condition == 1
    assert upgraded.max_enemy_roll > base.max_enemy_roll
