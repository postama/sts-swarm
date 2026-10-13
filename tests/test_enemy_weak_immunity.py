"""An enemy power can reject newly applied Weak while it remains present."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, PowerDefinition, Resource, Target, new_game
from spire_rl.game.content.board_game.powers import WEAK
from spire_rl.game.engine import _resolve


IMMUNE = PowerDefinition("test-weak-immunity", (), enemy_hp_loss_budget=True,
                         prevents_weak=True)


def test_weak_immunity_persists_at_zero_budget_until_power_removal():
    state = new_game(deck=(), enemy_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=IMMUNE))
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY))
    assert state.enemy_power_stacks[IMMUNE.key] == 0
    _resolve(state, Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY))
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=WEAK))
    assert state.enemy_weak == 0
    assert WEAK.key not in state.enemy_power_stacks
    _resolve(state, Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY, power=IMMUNE))
    _resolve(state, Effect(EffectType.APPLY_WEAK, 1, Target.ENEMY))
    assert state.enemy_weak == state.enemy_power_stacks[WEAK.key] == 1


def test_weak_immunity_is_visible_to_power_encoder():
    assert any(token.kind == 136 and token.resource == Resource.ENEMY_WEAK
               for token in mechanic_tokens(IMMUNE))
    assert SemanticEntityEncoder()(IMMUNE).shape == (64,)
