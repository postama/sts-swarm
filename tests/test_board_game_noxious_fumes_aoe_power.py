"""The upgraded Noxious Fumes power poisons a chosen enemy row."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, Effect, EffectType, EndTurn,
                           Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.powers import NOXIOUS_FUMES_AOE, POWERS
from spire_rl.game.engine import _resolve


def test_area_fumes_poison_scales_with_power_stacks():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF,
                           power=NOXIOUS_FUMES_AOE))
    pending = step(state, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    result = step(pending, ChooseEnemyTarget(0))
    assert result.enemy_poison == 2
    assert result.power_stacks[NOXIOUS_FUMES_AOE.key] == 2


def test_area_fumes_is_registered_and_encodes_chosen_row_target():
    assert POWERS[NOXIOUS_FUMES_AOE.key] is NOXIOUS_FUMES_AOE
    tokens = mechanic_tokens(NOXIOUS_FUMES_AOE)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY_ROW for token in tokens)
    assert SemanticEntityEncoder()(NOXIOUS_FUMES_AOE).shape == (64,)
