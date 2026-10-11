import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, HALT


@pytest.mark.parametrize(("card", "stance", "expected"), (
    (HALT, Stance.NEUTRAL, 1),
    (HALT, Stance.CALM, 1),
    (HALT, Stance.WRATH, 2),
    (HALT.upgraded(), Stance.NEUTRAL, 1),
    (HALT.upgraded(), Stance.WRATH, 3),
))
def test_halt_block_depends_on_wrath(card, stance, expected):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = stance
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.block, played.energy, played.stance) == (expected, 3, stance)


def test_halt_dexterity_modifies_both_block_grants():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = Stance.WRATH
    state.player_dexterity = 1
    state.hand = [HALT.key]
    assert step(state, PlayCard(0)).block == 4


def test_halt_variants_encode_wrath_conditional_block():
    for card in (HALT, HALT.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert len([token for token in tokens if token.kind == 5
                    and token.effect_type == EffectType.GAIN_BLOCK]) == 2
        assert any(token.kind == 72 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.WRATH for token in tokens)
