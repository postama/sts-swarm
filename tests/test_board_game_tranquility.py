import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TRANQUILITY


@pytest.mark.parametrize(("card", "expected_energy"), (
    (TRANQUILITY, 2), (TRANQUILITY.upgraded(), 3),
))
def test_tranquility_enters_calm_then_exhausts(card, expected_energy):
    state = new_game(deck=(card.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    state.stance = Stance.WRATH
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy) == (Stance.CALM, expected_energy)
    assert played.exhaust_pile == [card.key]


def test_tranquility_retains_until_played():
    state = new_game(deck=(TRANQUILITY.key,), cards=CARDS,
                     enemy_attack=0, hand_size=1)
    retained = step(state, EndTurn())
    assert retained.hand == [TRANQUILITY.key]


def test_tranquility_upgrade_only_changes_cost_and_encodes_stance():
    assert CARDS[TRANQUILITY.key] is TRANQUILITY
    assert CARDS[TRANQUILITY.upgraded().key] is TRANQUILITY.upgraded()
    assert TRANQUILITY.effects == TRANQUILITY.upgraded().effects
    assert TRANQUILITY.upgraded().cost == 0
    for card in (TRANQUILITY, TRANQUILITY.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.CHANGE_STANCE
                   and token.stance == Stance.CALM for token in tokens)
        assert any(token.kind == 7 for token in tokens)
        assert any(token.kind == 8 for token in tokens)
