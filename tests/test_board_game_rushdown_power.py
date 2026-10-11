from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, Resource, Stance,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, INJURY
from spire_rl.game.content.board_game.powers import POWERS, RUSHDOWN
from spire_rl.game.engine import _resolve


def test_rushdown_draws_on_first_wrath_entry_each_turn_only():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0, hand_size=1)
    state.draw_pile = [INJURY.key] * 5
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=RUSHDOWN))
    _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                           stance=Stance.CALM))
    assert state.hand == []
    _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                           stance=Stance.WRATH))
    assert state.hand == [INJURY.key] * 2
    _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                           stance=Stance.NEUTRAL))
    _resolve(state, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                           stance=Stance.WRATH))
    assert state.hand == [INJURY.key] * 2
    next_turn = step(state, EndTurn())
    assert next_turn.hand == [INJURY.key]
    _resolve(next_turn, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                               stance=Stance.NEUTRAL))
    _resolve(next_turn, Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                               stance=Stance.WRATH))
    assert next_turn.hand == [INJURY.key] * 3


def test_rushdown_power_encodes_wrath_condition_and_turn_limit():
    assert POWERS[RUSHDOWN.key] is RUSHDOWN
    tokens = mechanic_tokens(RUSHDOWN)
    assert any(token.trigger == Trigger.STANCE_CHANGED for token in tokens)
    assert any(token.kind == 80 and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.WRATH for token in tokens)
    assert any(token.kind == 60 and token.resource == Resource.TRIGGER_USES_THIS_TURN
               for token in tokens)
    assert any(token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS
               for token in tokens)
