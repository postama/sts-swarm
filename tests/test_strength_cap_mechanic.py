"""The board-game Strength patch clamps ordinary stacks to zero through eight."""

from spire_rl.game import Effect, EffectType, Target, new_game
from spire_rl.game.engine import _resolve


def test_ordinary_strength_stacks_clamp_both_owners_to_zero_and_eight():
    state = new_game(deck=())
    state.player_strength = -3
    state.enemy_strength = -2
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF))
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY))
    assert (state.player_strength, state.enemy_strength) == (0, 0)
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 20, Target.SELF))
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 20, Target.ENEMY))
    assert (state.player_strength, state.enemy_strength) == (8, 8)


def test_uncapped_strength_still_bypasses_ordinary_strength_patch():
    state = new_game(deck=())
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 10, Target.SELF,
                           ignore_strength_cap=True))
    _resolve(state, Effect(EffectType.GAIN_STRENGTH, 10, Target.ENEMY,
                           ignore_strength_cap=True))
    assert (state.player_strength, state.enemy_strength) == (10, 10)
