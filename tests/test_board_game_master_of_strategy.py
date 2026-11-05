from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, MASTER_OF_STRATEGY


def test_master_of_strategy_draws_three_then_exhausts():
    state = new_game(deck=(MASTER_OF_STRATEGY.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 3
    assert result.energy == 3
    assert result.exhaust_pile == [MASTER_OF_STRATEGY.key]


def test_upgraded_master_of_strategy_draws_four_then_exhausts():
    upgraded = MASTER_OF_STRATEGY.upgraded()
    state = new_game(deck=(upgraded.key,) * 5, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 4
    assert result.exhaust_pile == [upgraded.key]


def test_master_of_strategy_draws_source_count_and_encodes_resource():
    for card, count in ((MASTER_OF_STRATEGY, 3),
                        (MASTER_OF_STRATEGY.upgraded(), 4)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"] * count
        result = step(state, PlayCard(0))
        assert result.hand == ["BGStrike_W"] * count
        assert result.draw_pile == []
        assert result.exhaust_pile == [card.key]
        draw = next(t for t in mechanic_tokens(card)
                    if t.effect_type == EffectType.DRAW_CARDS)
        assert draw.resource == Resource.DRAW_PILE_CARDS
        assert draw.amount == log1p(count)
