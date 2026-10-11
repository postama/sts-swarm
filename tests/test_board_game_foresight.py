import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseScryDiscards, EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FORESIGHT, STRIKE_WATCHER
from spire_rl.game.content.board_game.powers import FORESIGHT as FORESIGHT_POWER


@pytest.mark.parametrize(("card", "stacks"), (
    (FORESIGHT, 3), (FORESIGHT.upgraded(), 4),
))
def test_foresight_card_scries_before_next_turn_draw(card, stacks):
    state = new_game(deck=(), cards=CARDS, hand_size=1, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 5
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[FORESIGHT_POWER.key]) == (2, stacks)
    assert card.effects[0].power is FORESIGHT_POWER
    pending = step(powered, EndTurn())
    assert len(pending.pending_scry_cards) == stacks
    assert pending.hand == []
    drawn = step(pending, ChooseScryDiscards())
    assert drawn.hand == [STRIKE_WATCHER.key]
    assert CARDS[card.key] is card
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == pytest.approx(math.log1p(stacks))
               for token in mechanic_tokens(card))
