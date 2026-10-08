from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DARK_EMBRACE
from spire_rl.game.content.board_game.powers import DARK_EMBRACE as POWER


def test_dark_embrace_card_and_upgrade_activate_exhaust_draw():
    for card, cost in ((DARK_EMBRACE, 2), (DARK_EMBRACE.upgraded(), 1)):
        state = new_game(deck=(card.key, "BGWrithe", "BGStrike_R"),
                         cards=CARDS, hand_size=2)
        state.hand = [card.key, "BGWrithe"]
        state.draw_pile = ["BGStrike_R"]
        after_power = step(state, PlayCard(0))
        assert after_power.energy == state.energy - cost
        assert after_power.power_stacks[POWER.key] == 1
        after_exhaust = step(after_power, PlayCard(0))
        assert "BGStrike_R" in after_exhaust.hand


def test_dark_embrace_card_encodes_power_and_cost():
    base = mechanic_tokens(DARK_EMBRACE)
    upgraded = mechanic_tokens(DARK_EMBRACE.upgraded())
    assert any(token.effect_type == EffectType.APPLY_POWER for token in base)
    assert any(token.kind == 18 for token in base)
    assert upgraded[2].amount < base[2].amount
