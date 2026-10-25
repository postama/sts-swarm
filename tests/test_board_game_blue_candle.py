from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Trigger, UseRelic, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import BLUE_CANDLE, RELICS


def test_blue_candle_exhausts_up_to_two_chosen_cards_once_per_combat():
    assert RELICS[BLUE_CANDLE.key] is BLUE_CANDLE
    state = new_game(deck=("BGFeel No Pain", "BGStrike_R", "BGStrike_R", "BGStrike_R"),
                     cards=CARDS, hand_size=4, relics=(BLUE_CANDLE,))
    power = step(state, PlayCard(state.hand.index("BGFeel No Pain")))
    action = UseRelic(0, (0, 2))
    assert action in legal_actions(power)
    result = step(power, action)
    assert result.block == 2
    assert result.hand == ["BGStrike_R"]
    assert result.exhaust_pile == ["BGStrike_R", "BGStrike_R"]
    assert result.cards_played_this_turn == power.cards_played_this_turn
    assert not any(isinstance(choice, UseRelic) for choice in legal_actions(result))


def test_blue_candle_encoder_preserves_selection_limit():
    tokens = mechanic_tokens(BLUE_CANDLE)
    assert any(token.trigger == Trigger.RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               and token.amount > 0 for token in tokens)


def test_blue_candle_may_exhaust_only_one_card():
    state = new_game(deck=("BGStrike_R", "BGDefend_R"), cards=CARDS,
                     hand_size=2, relics=(BLUE_CANDLE,))
    chosen = state.hand[0]
    assert UseRelic(0, (0,)) in legal_actions(state)
    after = step(state, UseRelic(0, (0,)))
    assert after.hand == [state.hand[1]]
    assert after.exhaust_pile == [chosen]
    assert not any(isinstance(action, UseRelic) for action in legal_actions(after))
