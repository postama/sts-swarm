"""Time Eater's three moves and one-time Haste use the source values."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, TIME_EATER_VARIANTS
from spire_rl.game.content.board_game.enemies.time_eater import make_time_eater
from spire_rl.game.content.board_game.powers import TIME_WARP, TIME_EATER_PHASE2_WARNING
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,reverb,haste_heal", (
    (0, 60, 2, 30), (10, 64, 3, 32),
))
def test_time_eater_cycle_and_haste(ascension, hp, reverb, haste_heal):
    state = new_game(deck=(), enemy=make_time_eater(ascension), player_hp=100)
    assert (state.enemy_hp, state.power_stacks[TIME_WARP.key]) == (hp, 5)
    assert state.enemy_power_stacks[TIME_EATER_PHASE2_WARNING.key] == 1
    state = step(state, EndTurn())
    assert (state.player_hp, state.power_stacks[TIME_WARP.key]) == (100 - 2 * reverb, 4)
    state = step(state, EndTurn())
    slimed = sum(pile.count("BGSlimed") for pile in
                 (state.hand, state.draw_pile, state.discard_pile, state.exhaust_pile))
    assert (slimed, state.power_stacks[TIME_WARP.key]) == (3, 3)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength,
            state.power_stacks[TIME_WARP.key]) == (94 - 2 * reverb, 1, 5)
    assert sum(pile.count("BGDazed") for pile in
               (state.hand, state.draw_pile, state.discard_pile, state.exhaust_pile)) == (
                   1 if ascension >= 10 else 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.power_stacks[TIME_WARP.key]) == (
        94 - 2 * reverb - 2 * (reverb + 1), 4)
    state.enemy_weak = 1
    state.enemy_vulnerable = 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert (state.enemy_hp, state.enemy_strength, state.enemy_weak,
            state.enemy_vulnerable, state.winner) == (haste_heal, 2, 0, 0, None)
    assert TIME_EATER_PHASE2_WARNING.key not in state.enemy_power_stacks
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, haste_heal, Target.ENEMY))
    assert state.winner == "player"


def test_time_eater_variants_encode_moves_phase_and_power():
    assert {enemy.key for enemy in TIME_EATER_VARIANTS} == {
        "BGTimeEater", "BGTimeEater_a10"}
    for enemy in TIME_EATER_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 22 for token in tokens) == 3
        assert any(token.kind == 135 for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.target == Target.ENEMY for token in tokens)
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_PLAYERS for token in tokens) == 3
        assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
                   and token.target == Target.ALL_PLAYERS for token in tokens) == (
                       enemy.key.endswith("_a10"))
        assert SemanticEntityEncoder()(enemy).shape == (64,)


def test_time_eater_reverberate_applies_vulnerable_to_each_hit_before_block():
    state = new_game(deck=(), enemy=make_time_eater(), player_hp=30)
    state.player_vulnerable = 1
    state.block = 3

    after = step(state, EndTurn())
    assert after.player_hp == 27
    assert after.block == 0
    assert after.power_stacks[TIME_WARP.key] == 4


def test_time_eater_phase_warning_marks_first_defeat_revival():
    assert TIME_EATER_PHASE2_WARNING.marks_first_defeat_revival
    assert mechanic_tokens(TIME_EATER_PHASE2_WARNING) != mechanic_tokens(TIME_WARP)


def test_time_eater_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_time_eater(21)
