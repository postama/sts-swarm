import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Stance,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, EMPTY_BODY


@pytest.mark.parametrize(("card", "block"), (
    (EMPTY_BODY, 2), (EMPTY_BODY.upgraded(), 3),
))
def test_empty_body_exits_calm_and_gains_block_and_energy(card, block):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    state.stance = Stance.CALM
    played = step(state, PlayCard(0))
    assert (played.block, played.energy, played.stance) == (
        block, 4, Stance.NEUTRAL)


def test_empty_body_exits_wrath_before_end_turn_damage():
    state = new_game(deck=(EMPTY_BODY.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    ended = step(played, EndTurn())
    assert (ended.stance, ended.player_hp) == (Stance.NEUTRAL, state.player_hp)


def test_empty_body_variants_encode_block_then_neutral():
    assert CARDS[EMPTY_BODY.key] is EMPTY_BODY
    assert CARDS[EMPTY_BODY.upgraded().key] is EMPTY_BODY.upgraded()
    for card in (EMPTY_BODY, EMPTY_BODY.upgraded()):
        tokens = mechanic_tokens(card)
        block_position = next(i for i, token in enumerate(tokens)
                              if token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK)
        stance_position = next(i for i, token in enumerate(tokens)
                               if token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE)
        assert block_position < stance_position
        assert tokens[stance_position].stance == Stance.NEUTRAL
        assert tokens[block_position].resource == Resource.PLAYER_BLOCK
        assert tokens[block_position].amount == math.log1p(
            2 if card is EMPTY_BODY else 3)
