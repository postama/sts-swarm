"""An informational enemy power can expose a first-defeat phase change."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Resource, Target, Trigger, new_game
from spire_rl.game.definitions import PowerDefinition
from spire_rl.game.engine import _resolve


WARNING = PowerDefinition("warning", (), max_stacks=1,
                          marks_first_defeat_revival=True)


def test_phase_warning_power_applies_removes_and_is_encoded():
    enemy = EnemyDefinition("two-phases", 10, 0)
    state = new_game(deck=(), enemy=enemy)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.ENEMY,
                           power=WARNING))
    assert state.enemy_power_stacks[WARNING.key] == 1
    clone = state.clone()
    assert clone.enemy_power_stacks[WARNING.key] == 1
    _resolve(state, Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                           power=WARNING))
    assert WARNING.key not in state.enemy_power_stacks
    tokens = mechanic_tokens(WARNING)
    assert any(token.kind == 176 and token.trigger == Trigger.ENEMY_DEFEATED
               and token.resource == Resource.ENEMY_PHASE for token in tokens)
    assert SemanticEntityEncoder()(WARNING).shape == (64,)
