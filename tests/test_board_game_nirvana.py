import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseScryDiscards, EffectType, PlayCard, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, NIRVANA, STRIKE_WATCHER, THIRD_EYE


@pytest.mark.parametrize(("card", "bonus"), (
    (NIRVANA, 1), (NIRVANA.upgraded(), 2),
))
def test_nirvana_gains_block_once_when_third_eye_scries(card, bonus):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, THIRD_EYE.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 3
    powered = step(state, PlayCard(0))
    pending = step(powered, PlayCard(0))
    assert (pending.block, pending.power_stacks["NirvanaPower"]) == (2 + bonus, bonus)
    finished = step(pending, ChooseScryDiscards((0, 1, 2)))
    assert finished.block == 2 + bonus
    assert CARDS[card.key] is card
    tokens = mechanic_tokens(card)
    assert any(token.trigger == Trigger.SCRY for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == pytest.approx(math.log1p(bonus))
               for token in tokens)
