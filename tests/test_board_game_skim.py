from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import EffectType, Resource
from spire_rl.game.content.board_game.cards import CARDS, SKIM


def test_skim_draws_three_cards_for_one_energy():
    state = new_game(deck=(SKIM.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (2, 3)


def test_upgraded_skim_draws_four_cards():
    upgraded = SKIM.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (2, 4)


def test_skim_draws_from_pile_and_encodes_upgraded_quantity():
    for card, count in ((SKIM, 3), (SKIM.upgraded(), 4)):
        state = new_game(deck=(card.key, *("BGStrike_W" for _ in range(count))),
                         cards=CARDS, hand_size=1)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"] * count
        state.discard_pile = []
        result = step(state, PlayCard(0))
        assert result.hand == ["BGStrike_W"] * count
        assert result.draw_pile == []
        draw = next(t for t in mechanic_tokens(card)
                    if t.effect_type == EffectType.DRAW_CARDS)
        assert draw.resource == Resource.DRAW_PILE_CARDS
        assert draw.amount == log1p(count)
