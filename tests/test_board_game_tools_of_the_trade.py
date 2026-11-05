import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, DiscardCard, EffectType, EndTurn, PlayCard,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, TOOLS_OF_THE_TRADE
from spire_rl.game.content.board_game.cards.tools_of_the_trade import POWER


@pytest.mark.parametrize("card,cost", (
    (TOOLS_OF_THE_TRADE, 1), (TOOLS_OF_THE_TRADE.upgrade, 0),
))
def test_tools_of_the_trade_draws_then_chooses_discard_next_turn(card, cost):
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGStrike_G", "BGDefend_G"]
    played = step(state, PlayCard(0))
    assert played.energy == state.energy - cost
    assert played.power_stacks[POWER.key] == 1
    assert played.active_powers == [card.key]
    pending = step(played, EndTurn())
    assert pending.hand == ["BGDefend_G", "BGStrike_G"]
    assert pending.pending_discard_count == 1
    kept = step(pending, DiscardCard(0))
    assert kept.hand == ["BGStrike_G"]
    assert kept.discard_pile == ["BGDefend_G"]


def test_tools_of_the_trade_registered_and_encodes_power_sequence():
    assert CARDS[TOOLS_OF_THE_TRADE.key] is TOOLS_OF_THE_TRADE
    assert CARDS[TOOLS_OF_THE_TRADE.upgrade.key] is TOOLS_OF_THE_TRADE.upgrade
    for card in (TOOLS_OF_THE_TRADE, TOOLS_OF_THE_TRADE.upgrade):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_THEN_DISCARD_CHOICE
                   for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
        assert any(token.effect_type == EffectType.DISCARD_CHOSEN_HAND for token in tokens)


def test_two_tools_of_the_trade_copies_resolve_draw_discard_sequentially():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand_size = 0
    state.hand = [TOOLS_OF_THE_TRADE.key, TOOLS_OF_THE_TRADE.key]
    state.draw_pile = ["BGStrike_G", "BGDefend_G"]
    first = step(state, PlayCard(0))
    both = step(first, PlayCard(0))
    assert both.power_stacks[POWER.key] == 2

    pending_first = step(both, EndTurn())
    assert pending_first.hand == ["BGDefend_G"]
    assert pending_first.pending_discard_count == 1
    pending_second = step(pending_first, DiscardCard(0))
    assert pending_second.hand == ["BGStrike_G"]
    assert pending_second.pending_discard_count == 1
    done = step(pending_second, DiscardCard(0))
    assert done.hand == []
    assert done.discard_pile == ["BGDefend_G", "BGStrike_G"]
