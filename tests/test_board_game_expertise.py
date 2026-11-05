from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, EXPERTISE


def test_expertise_draws_up_to_six_or_seven_cards_after_play():
    for card, target in ((EXPERTISE, 6), (EXPERTISE.upgraded(), 7)):
        state = new_game(deck=(card.key, *(["BGStrike_G"] * 8)),
                         cards=CARDS, hand_size=1)
        state.hand = [card.key, "BGStrike_G", "BGStrike_G"]
        state.draw_pile = ["BGStrike_G"] * 8
        state.discard_pile = []
        result = step(state, PlayCard(0))
        assert len(result.hand) == target
        assert result.energy == state.energy - 1
        assert result.discard_pile == [card.key]


def test_expertise_encoder_preserves_hand_size_target():
    for card, target in ((EXPERTISE, 6), (EXPERTISE.upgraded(), 7)):
        assert CARDS[card.key] is card
        token = next(t for t in mechanic_tokens(card)
                     if t.effect_type == EffectType.DRAW_TO_HAND_SIZE)
        assert token.resource == Resource.HAND_CARDS
        assert token.amount > 0
        assert card.effects[0].amount == target


def test_expertise_only_draws_the_missing_cards_up_to_its_target():
    for card, target in ((EXPERTISE, 6), (EXPERTISE.upgrade, 7)):
        for held in (0, 5, 8):
            state = new_game(deck=(), cards=CARDS)
            state.hand = [card.key] + ["BGStrike_G"] * held
            state.draw_pile = ["BGDefend_G"] * 8
            result = step(state, PlayCard(0))
            expected_draw = max(0, target - held)
            assert result.hand == (["BGStrike_G"] * held +
                                   ["BGDefend_G"] * expected_draw)
            assert len(result.draw_pile) == 8 - expected_draw

        draw = next(token for token in mechanic_tokens(card)
                    if token.kind == 5 and token.effect_type == EffectType.DRAW_TO_HAND_SIZE)
        assert draw.resource == Resource.HAND_CARDS
        assert draw.amount == log1p(target)
