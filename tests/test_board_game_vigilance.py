import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Stance,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, VIGILANCE


@pytest.mark.parametrize(("card", "expected_block"), (
    (VIGILANCE, 2), (VIGILANCE.upgraded(), 3),
))
def test_vigilance_gains_block_then_enters_calm(card, expected_block):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.block, played.stance, played.energy) == (
        expected_block, Stance.CALM, 1)


def test_vigilance_leaves_wrath_before_end_turn_damage():
    state = new_game(deck=(VIGILANCE.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    ended = step(played, EndTurn())
    assert (ended.stance, ended.player_hp) == (Stance.CALM, state.player_hp)


def test_vigilance_variants_encode_block_then_calm():
    assert CARDS[VIGILANCE.key] is VIGILANCE
    assert CARDS[VIGILANCE.upgraded().key] is VIGILANCE.upgraded()
    for card in (VIGILANCE, VIGILANCE.upgraded()):
        tokens = mechanic_tokens(card)
        block_position = next(i for i, token in enumerate(tokens)
                              if token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK)
        stance_position = next(i for i, token in enumerate(tokens)
                               if token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE)
        assert block_position < stance_position
        assert tokens[block_position].target == Target.ANY_PLAYER
        assert tokens[block_position].resource == Resource.PLAYER_BLOCK
        assert tokens[stance_position].target == Target.SELF
        assert tokens[stance_position].stance == Stance.CALM
