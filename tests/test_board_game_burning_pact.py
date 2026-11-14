from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import BURNING_PACT, CARDS


def test_burning_pact_exhausts_before_drawing_two_or_three():
    for card, drawn in ((BURNING_PACT, 2), (BURNING_PACT.upgraded(), 3)):
        state = new_game(deck=(card.key, "BGInjury", "BGStrike_R",
                               "BGSentinel", "BGDefend_R"),
                         cards=CARDS, hand_size=2)
        state.hand = [card.key, "BGInjury"]
        state.draw_pile = ["BGDefend_R", "BGSentinel", "BGStrike_R"]
        state.discard_pile = []
        action = PlayCard(0, hand_indices=(0,))
        assert action in legal_actions(state)
        assert PlayCard(0) not in legal_actions(state)
        result = step(state, action)
        assert result.exhaust_pile == ["BGInjury"]
        assert result.hand == ["BGStrike_R", "BGSentinel", "BGDefend_R"][:drawn]
        assert result.energy == state.energy - 1


def test_burning_pact_can_draw_when_no_other_card_remains():
    state = new_game(deck=(BURNING_PACT.key, "BGStrike_R", "BGDefend_R"),
                     cards=CARDS, hand_size=1)
    state.hand = [BURNING_PACT.key]
    state.draw_pile = ["BGDefend_R", "BGStrike_R"]
    result = step(state, PlayCard(0))
    assert result.exhaust_pile == []
    assert result.hand == ["BGStrike_R", "BGDefend_R"]


def test_burning_pact_triggers_exhausted_sentinel_before_draw():
    state = new_game(deck=(), cards=CARDS)
    state.hand = [BURNING_PACT.key, "BGSentinel"]
    state.draw_pile = ["BGStrike_R", "BGDefend_R"]

    result = step(state, PlayCard(0, hand_indices=(0,)))
    assert result.exhaust_pile == ["BGSentinel"]
    assert result.hand == ["BGDefend_R", "BGStrike_R"]
    assert result.energy == state.energy - 1 + 2


def test_burning_pact_encoder_preserves_order_and_minimum_choice():
    for card, expected_draw in ((BURNING_PACT, 2), (BURNING_PACT.upgraded(), 3)):
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.EXHAUST_CHOSEN_CARDS, EffectType.DRAW_CARDS]
        assert effects[0].min_chosen_cards > 0
        assert card.effects[1].amount == expected_draw
