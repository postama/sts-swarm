from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import POTIONS, SNECKO_OIL
from spire_rl.game.definitions import EffectType


FILLER = CardDefinition("filler", 0, ())


def test_snecko_oil_draws_five_then_places_two_dazed_on_top():
    assert POTIONS[SNECKO_OIL.key] is SNECKO_OIL
    state = new_game(deck=("filler",) * 7, cards={"filler": FILLER}, hand_size=1,
                     potions=(SNECKO_OIL,))
    after = step(state, UsePotion(0))
    assert len(after.hand) == 6
    assert after.draw_pile == ["filler", "BGDazed", "BGDazed"]
    assert after.potions == []
    assert state.potions == [SNECKO_OIL]


def test_snecko_oil_encodes_ordered_draw_and_generated_cards():
    tokens = mechanic_tokens(SNECKO_OIL)
    assert [token.effect_type for token in tokens if token.kind == 5][:2] == [
        EffectType.DRAW_CARDS, EffectType.ADD_TO_DRAW_TOP]
    assert any(token.kind == 12 for token in tokens)


def test_snecko_oil_adds_dazed_even_when_draw_is_prevented():
    state = new_game(deck=(FILLER.key,) * 7, cards={FILLER.key: FILLER},
                     hand_size=1, potions=(SNECKO_OIL,))
    state.no_draw = True
    before_hand = state.hand.copy()
    before_draw = state.draw_pile.copy()

    after = step(state, UsePotion(0))
    assert after.hand == before_hand
    assert after.draw_pile == before_draw + ["BGDazed", "BGDazed"]
    assert after.potions == []
