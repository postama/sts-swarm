from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import DARK_EMBRACE, POWERS


def test_dark_embrace_stacks_draw_per_exhausted_card():
    assert POWERS[DARK_EMBRACE.key] is DARK_EMBRACE
    state = new_game(deck=("BGWrithe", "BGStrike_R", "BGStrike_R"),
                     cards=CARDS, hand_size=1)
    state.hand = ["BGWrithe"]
    state.draw_pile = ["BGStrike_R", "BGStrike_R"]
    state.player_power_definitions[DARK_EMBRACE.key] = DARK_EMBRACE
    state.power_stacks[DARK_EMBRACE.key] = 2
    result = step(state, PlayCard(0))
    assert result.hand == ["BGStrike_R", "BGStrike_R"]
    assert result.energy == state.energy - 1


def test_dark_embrace_timing_scaling_and_condition_are_encoded():
    tokens = mechanic_tokens(DARK_EMBRACE)
    assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
    assert any(token.kind == 25 for token in tokens)
    assert any(token.kind == 28 for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
