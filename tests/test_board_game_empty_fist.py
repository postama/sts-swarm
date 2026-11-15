import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, EMPTY_FIST


@pytest.mark.parametrize(("card", "expected_hp"), (
    (EMPTY_FIST, 7), (EMPTY_FIST.upgraded(), 6),
))
def test_empty_fist_uses_wrath_bonus_before_exiting(card, expected_hp):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.stance, played.energy) == (
        expected_hp, Stance.NEUTRAL, 2)


def test_empty_fist_exits_calm_after_damage_and_gains_energy():
    state = new_game(deck=(EMPTY_FIST.key,), cards=CARDS,
                     enemy_hp=10, enemy_attack=0, hand_size=1)
    state.stance = Stance.CALM
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.energy, played.stance) == (
        8, 4, Stance.NEUTRAL)


def test_empty_fist_variants_encode_damage_then_neutral():
    assert CARDS[EMPTY_FIST.key] is EMPTY_FIST
    assert CARDS[EMPTY_FIST.upgraded().key] is EMPTY_FIST.upgraded()
    for card in (EMPTY_FIST, EMPTY_FIST.upgraded()):
        tokens = mechanic_tokens(card)
        damage_position = next(i for i, token in enumerate(tokens)
                               if token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE)
        stance_position = next(i for i, token in enumerate(tokens)
                               if token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE)
        assert damage_position < stance_position
        assert tokens[stance_position].stance == Stance.NEUTRAL
        assert tokens[damage_position].resource == Resource.ENEMY_HP
        assert tokens[damage_position].amount == math.log1p(
            2 if card is EMPTY_FIST else 3)
