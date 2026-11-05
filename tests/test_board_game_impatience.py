from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IMPATIENCE


def test_impatience_draws_without_attacks_in_remaining_hand():
    for card, count in ((IMPATIENCE, 2), (IMPATIENCE.upgraded(), 3)):
        state = new_game(deck=(card.key, "BGInjury", "BGStrike_R"),
                         cards=CARDS, hand_size=3)
        state.hand = [card.key, "BGInjury"]
        state.draw_pile = ["BGStrike_R"] * count
        result = step(state, PlayCard(0))
        assert result.hand == ["BGInjury"] + ["BGStrike_R"] * count
        assert result.draw_pile == []
        assert result.energy == state.energy


def test_impatience_does_not_draw_while_attack_remains():
    state = new_game(deck=(IMPATIENCE.key, "BGStrike_R", "BGInjury"),
                     cards=CARDS, hand_size=3)
    state.hand = [IMPATIENCE.key, "BGStrike_R"]
    state.draw_pile = ["BGInjury"]
    result = step(state, PlayCard(0))
    assert result.hand == ["BGStrike_R"]
    assert result.draw_pile == ["BGInjury"]


def test_impatience_encoder_records_conditional_draw_amount():
    base = next(t for t in mechanic_tokens(IMPATIENCE) if t.effect_type)
    upgraded = next(t for t in mechanic_tokens(IMPATIENCE.upgraded()) if t.effect_type)
    assert base.effect_type == upgraded.effect_type == EffectType.DRAW_CARDS
    assert base.resource == upgraded.resource == Resource.DRAW_PILE_CARDS
    assert base.attacks_in_hand_condition == upgraded.attacks_in_hand_condition == 1
    assert upgraded.amount > base.amount
