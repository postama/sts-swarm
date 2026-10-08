from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SCRAWL


def test_scrawl_draws_five_exhausts_and_upgrade_costs_zero():
    for card, cost in ((SCRAWL, 1), (SCRAWL.upgraded(), 0)):
        state = new_game(deck=(card.key, *(["BGStrike_W"] * 5)),
                         cards=CARDS, hand_size=1)
        state.hand = [card.key]
        state.draw_pile = ["BGStrike_W"] * 5
        state.discard_pile = []
        result = step(state, PlayCard(0))
        assert result.hand == ["BGStrike_W"] * 5
        assert result.exhaust_pile == [card.key]
        assert result.energy == state.energy - cost


def test_scrawl_encoder_preserves_draw_amount_and_exhaust():
    for card in (SCRAWL, SCRAWL.upgraded()):
        assert CARDS[card.key] is card
        assert card.exhaust
        assert card.effects[0].amount == 5
        tokens = mechanic_tokens(card)
        assert any(t.effect_type == EffectType.DRAW_CARDS for t in tokens)
        assert any(t.kind == 7 for t in tokens)
