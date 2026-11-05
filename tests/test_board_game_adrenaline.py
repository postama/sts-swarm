from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import ADRENALINE, CARDS


def test_adrenaline_gains_one_energy_draws_two_and_exhausts():
    state = new_game(deck=(ADRENALINE.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (4, 2)
    assert result.exhaust_pile == [ADRENALINE.key]


def test_upgraded_adrenaline_gains_two_energy():
    upgraded = ADRENALINE.upgraded()
    state = new_game(deck=(upgraded.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (5, 2)
    assert result.exhaust_pile == [upgraded.key]


def test_adrenaline_energy_precedes_draw_and_encodes_both_quantities():
    for card, energy in ((ADRENALINE, 1), (ADRENALINE.upgraded(), 2)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_G", "BGDefend_G"]
        result = step(state, PlayCard(0))
        assert result.energy == state.energy + energy
        assert result.hand == ["BGDefend_G", "BGStrike_G"]
        assert result.exhaust_pile == [card.key]
        effects = [t for t in mechanic_tokens(card) if t.kind == 5]
        assert [t.effect_type for t in effects] == [
            EffectType.GAIN_ENERGY, EffectType.DRAW_CARDS]
        assert [t.resource for t in effects] == [
            Resource.ENERGY, Resource.DRAW_PILE_CARDS]
        assert [t.amount for t in effects] == [log1p(energy), log1p(2)]
