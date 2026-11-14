"""Nemesis uses the source's burn, slash, fire, scythe cycle."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, NEMESIS_VARIANTS
from spire_rl.game.content.board_game.enemies.nemesis import make_nemesis
from spire_rl.game.content.board_game.powers import INTANGIBLE_ENEMY
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,slash,scythe,burns,fire_count,secondary_burn", (
    (0, 30, 4, 7, 4, 2, 1),
    (1, 35, 5, 8, 5, 2, 1),
    (12, 36, 6, 8, 5, 3, 2),
))
def test_nemesis_source_values_and_move_cycle(
        ascension, hp, slash, scythe, burns, fire_count, secondary_burn):
    enemy = make_nemesis(ascension)
    assert enemy.hp == hp
    assert enemy.scripted_loop_start == 2
    opening, slash_move, fire_move, scythe_move = enemy.scripted_moves
    assert opening.effects[0].amount == burns
    assert slash_move.effects[0].amount == slash
    assert scythe_move.effects[0].amount == scythe
    assert sum(effect.type == EffectType.DEAL_DAMAGE
               for effect in fire_move.effects) == fire_count
    assert fire_move.effects[-2].amount == secondary_burn
    assert all(move.effects[-1].power is INTANGIBLE_ENEMY
               for move in enemy.scripted_moves)
    assert all(effect.target == Target.ALL_PLAYERS
               for move in enemy.scripted_moves for effect in move.effects
               if effect.type in (EffectType.DEAL_DAMAGE,
                                  EffectType.ADD_TO_DISCARD))


def test_nemesis_turns_apply_alternating_intangible_and_burns():
    state = new_game(deck=(), enemy=make_nemesis(), player_hp=100)
    state = step(state, EndTurn())
    assert state.player_hp == 100
    assert sum(pile.count("BGBurn") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 4
    assert state.enemy_power_turn_ends_remaining == {INTANGIBLE_ENEMY.key: 1}
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert state.enemy_hp == 30
    state.hand.clear()
    state.draw_pile.clear()
    state.discard_pile.clear()
    state = step(state, EndTurn())
    assert state.player_hp == 96
    assert INTANGIBLE_ENEMY.key not in state.enemy_power_stacks
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert state.enemy_hp == 25
    state = step(state, EndTurn())
    assert state.player_hp == 92
    assert state.enemy_power_turn_ends_remaining == {INTANGIBLE_ENEMY.key: 1}
    assert sum(pile.count("BGBurn") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 1
    state.hand.clear()
    state.draw_pile.clear()
    state.discard_pile.clear()
    state = step(state, EndTurn())
    assert state.player_hp == 85
    assert INTANGIBLE_ENEMY.key not in state.enemy_power_stacks
    assert state.enemy_move_index == 2


def test_nemesis_ascension_twelve_fire_hits_three_times_and_adds_two_burns():
    state = new_game(deck=(), enemy=make_nemesis(12), player_hp=100)
    state = step(state, EndTurn())
    assert sum(pile.count("BGBurn") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 5
    state.hand.clear()
    state.draw_pile.clear()
    state.discard_pile.clear()
    state = step(state, EndTurn())
    assert state.player_hp == 94
    state.hand.clear()
    state.draw_pile.clear()
    state.discard_pile.clear()

    after_fire = step(state, EndTurn())
    assert after_fire.player_hp == 88
    assert sum(pile.count("BGBurn") for pile in
               (after_fire.hand, after_fire.draw_pile,
                after_fire.discard_pile)) == 2
    assert after_fire.enemy_power_turn_ends_remaining == {
        INTANGIBLE_ENEMY.key: 1}


def test_nemesis_registry_and_encoder_include_timed_power():
    assert all(ENEMIES[enemy.key] is enemy for enemy in NEMESIS_VARIANTS)
    tokens = mechanic_tokens(NEMESIS_VARIANTS[0])
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DISCARD
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.kind == 142 for token in tokens)
    assert SemanticEntityEncoder()(NEMESIS_VARIANTS[0]).shape == (64,)


def test_nemesis_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_nemesis(21)
