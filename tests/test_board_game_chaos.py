import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CHAOS
from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING


@pytest.mark.parametrize("roll,orb", ((1, LIGHTNING), (2, LIGHTNING),
                                      (3, FROST), (4, FROST),
                                      (5, DARK), (6, DARK)))
def test_chaos_channels_orb_matching_locked_die(roll, orb):
    state = new_game(deck=(CHAOS.key,), cards=CARDS, hand_size=1, enemy_attack=0)
    state.enemy_roll = roll
    state.die_roll_locked = True
    played = step(state, PlayCard(0))
    assert played.orbs == [orb]
    assert played.energy == state.energy - 1


def test_upgraded_chaos_costs_zero_with_same_die_choices():
    upgraded = CHAOS.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_attack=0)
    state.enemy_roll = 6
    played = step(state, PlayCard(0))
    assert played.orbs == [DARK]
    assert played.energy == state.energy


def test_chaos_encoding_exposes_orb_die_ranges():
    tokens = [token for token in mechanic_tokens(CHAOS)
              if token.effect_type == EffectType.CHANNEL_ORB]
    assert [(token.min_enemy_roll, token.max_enemy_roll) for token in tokens] == [
        (math.log1p(low), math.log1p(high))
        for low, high in ((1, 2), (3, 4), (5, 6))
    ]
