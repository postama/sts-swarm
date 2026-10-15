"""Source Noxious Fumes applies stack-scaled Poison after each draw."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import ChooseEnemyTarget, Effect, EffectType, EndTurn, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.powers import NOXIOUS_FUMES, POWERS
from spire_rl.game.engine import _resolve


def test_single_target_fumes_stacks_and_poison_starts_next_turn():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=NOXIOUS_FUMES))
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=NOXIOUS_FUMES))
    assert (state.enemy_poison, state.power_stacks[NOXIOUS_FUMES.key]) == (0, 3)
    after_turn = step(step(state, EndTurn()), ChooseEnemyTarget(0))
    assert after_turn.enemy_poison == 3
    later = step(step(after_turn, EndTurn()), ChooseEnemyTarget(0))
    assert (later.enemy_hp, later.enemy_poison) == (27, 6)


def test_single_target_fumes_is_registered_with_timed_poison_encoding():
    assert POWERS[NOXIOUS_FUMES.key] is NOXIOUS_FUMES
    tokens = mechanic_tokens(NOXIOUS_FUMES)
    assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POISON
               and token.target == Target.CHOSEN_ENEMY for token in tokens)
    assert SemanticEntityEncoder()(NOXIOUS_FUMES).shape == (64,)
