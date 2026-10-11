import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Stance, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, CRESCENDO, INJURY, RUSHDOWN
from spire_rl.game.content.board_game.powers import RUSHDOWN as RUSHDOWN_POWER


@pytest.mark.parametrize(("card", "draw_count"), (
    (RUSHDOWN, 2), (RUSHDOWN.upgraded(), 3),
))
def test_rushdown_card_draws_when_subsequently_entering_wrath(card, draw_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, CRESCENDO.key]
    state.draw_pile = [INJURY.key] * 4
    powered = step(state, PlayCard(0))
    assert (powered.power_stacks[RUSHDOWN_POWER.key], powered.hand) == (
        draw_count, [CRESCENDO.key])
    entered = step(powered, PlayCard(0))
    assert (entered.stance, entered.hand) == (
        Stance.WRATH, [INJURY.key] * draw_count)


def test_rushdown_card_encodes_nested_stance_trigger_and_draw():
    for card in (RUSHDOWN, RUSHDOWN.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_POWER
                   for token in tokens)
        assert any(token.trigger == Trigger.STANCE_CHANGED for token in tokens)
        assert any(token.kind == 80 and token.stance == Stance.WRATH
                   for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS
                   for token in tokens)
