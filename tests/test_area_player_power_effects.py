"""Area player powers retain their target while resolving in solo combat."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EnemyDefinition, Target, new_game
from spire_rl.game.content.board_game.powers import TIME_WARP
from spire_rl.game.engine import _resolve


def test_area_player_power_apply_remove_and_encoding():
    apply = Effect(EffectType.APPLY_POWER, 5, Target.ALL_PLAYERS,
                   power=TIME_WARP)
    remove = Effect(EffectType.REMOVE_POWER, 0, Target.ALL_PLAYERS,
                    power=TIME_WARP)
    state = new_game(deck=())

    _resolve(state, apply)
    assert state.power_stacks[TIME_WARP.key] == 5
    _resolve(state, remove)
    assert TIME_WARP.key not in state.power_stacks

    enemy = EnemyDefinition("area_power_test", 1, 0,
                            prebattle_effects=(apply, remove))
    tokens = mechanic_tokens(enemy)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_POWER
               and token.target == Target.ALL_PLAYERS for token in tokens)
