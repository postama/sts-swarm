import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Stance, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, STUDY


_GRANT = CardDefinition("study_power_grant_test", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=STUDY),
), power=True)
_FILLER = CardDefinition("study_power_filler_test", 0, ())
_CARDS = {card.key: card for card in (_GRANT, _FILLER)}


@pytest.mark.parametrize(("stance", "drawn"), (
    (Stance.CALM, 3), (Stance.NEUTRAL, 1),
))
def test_study_draws_two_after_normal_draw_only_in_calm(stance, drawn):
    state = new_game(deck=(), cards=_CARDS, hand_size=1, enemy_attack=0)
    state.hand = [_GRANT.key]
    state.draw_pile = [_FILLER.key] * 4
    powered = step(state, PlayCard(0))
    powered.stance = stance
    next_turn = step(powered, EndTurn())
    assert POWERS[STUDY.key] is STUDY
    assert len(next_turn.hand) == drawn
    assert len(next_turn.draw_pile) == 4 - drawn


def test_study_encoder_marks_postdraw_calm_condition():
    tokens = mechanic_tokens(STUDY)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.kind == 80 and token.stance == Stance.CALM for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
