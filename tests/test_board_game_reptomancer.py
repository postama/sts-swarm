"""Pinned source: BGReptomancer.java and BGSnakeDagger.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, REPTOMANCER_VARIANTS
from spire_rl.game.content.board_game.enemies.reptomancer import make_reptomancer
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,first,second,dazed", (
    (0, 35, (3, 3), (7,), 0),
    (1, 40, (7,), (4, 4), 1),
    (12, 42, (7,), (4, 4), 2),
))
def test_reptomancer_source_variants(ascension, hp, first, second, dazed):
    enemy = make_reptomancer(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == hp
    assert [effect.amount for effect in enemy.scripted_moves[1].effects
            if effect.type == EffectType.DEAL_DAMAGE] == list(first)
    assert [effect.amount for effect in enemy.scripted_moves[2].effects
            if effect.type == EffectType.DEAL_DAMAGE] == list(second)
    assert sum(effect.amount for effect in enemy.scripted_moves[1].effects
               if effect.type == EffectType.ADD_TO_DRAW_TOP) == dazed
    assert all(effect.target == Target.ALL_PLAYERS
               for move in enemy.scripted_moves[1:] for effect in move.effects
               if effect.type in (EffectType.DEAL_DAMAGE,
                                  EffectType.ADD_TO_DRAW_TOP))
    assert enemy.scripted_moves[1].next_if_summons_alive == 2
    assert enemy.scripted_moves[1].next_if_no_summons == 0


def test_reptomancer_summons_two_fixed_dagger_slots_and_cycles():
    state = new_game(deck=(), enemy=REPTOMANCER_VARIANTS[0], player_hp=100)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 1
    assert [(member.definition.key, member.summon_slot)
            for member in state.enemy_members[1:]] == [
                ("BGSnakeDagger", 0), ("BGSnakeDagger", 1)]
    assert state.player_hp == 100
    state = step(state, EndTurn())
    assert state.player_hp == 90  # 3+3 from Reptomancer, 2+2 from daggers
    assert state.enemy_move_index == 2
    state = step(state, EndTurn())
    assert state.player_hp == 73  # 7 from Reptomancer, 5+5 from daggers
    assert state.enemy_move_index == 0
    assert len(state.living_enemy_indices()) == 1
    state = step(state, EndTurn())
    assert len(state.living_enemy_indices()) == 3
    assert [(member.summon_slot, member.definition.key)
            for member in state.enemy_members[-2:]] == [
                (0, "BGSnakeDagger"), (1, "BGSnakeDagger")]


def test_reptomancer_skips_second_attack_if_daggers_dead_before_first():
    state = new_game(deck=(), enemy=REPTOMANCER_VARIANTS[0], player_hp=100)
    state = step(state, EndTurn())
    for index in (1, 2):
        state.switch_enemy(index)
        _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    state.switch_enemy(0)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 0
    assert state.enemy_attack == 0
    state = step(state, EndTurn())
    assert len(state.living_enemy_indices()) == 3


def test_ascended_reptomancer_bite_adds_dazed_even_without_daggers():
    state = new_game(deck=(), enemy=REPTOMANCER_VARIANTS[2], player_hp=100)
    state = step(state, EndTurn())
    for index in (1, 2):
        state.switch_enemy(index)
        _resolve(state, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    state.switch_enemy(0)

    after_bite = step(state, EndTurn())
    assert (after_bite.player_hp, after_bite.enemy_move_index,
            after_bite.enemy_attack) == (93, 0, 0)
    assert sum(pile.count("BGDazed") for pile in
               (after_bite.hand, after_bite.draw_pile,
                after_bite.discard_pile)) == 2
    after_summon = step(after_bite, EndTurn())
    assert len(after_summon.living_enemy_indices()) == 3


def test_high_ascension_bite_adds_dazed_and_buff_strike_gains_strength():
    state = new_game(deck=(), enemy=REPTOMANCER_VARIANTS[2], player_hp=100)
    state = step(step(state, EndTurn()), EndTurn())
    assert state.player_hp == 89  # bite 7, dagger slashes 2+2
    assert sum(pile.count("BGDazed") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 2
    assert state.enemy_move_index == 2
    state = step(state, EndTurn())
    assert state.enemy_strength == 1
    assert state.enemy_move_index == 0


def test_reptomancer_branch_and_damage_are_model_inputs():
    tokens = mechanic_tokens(REPTOMANCER_VARIANTS[2])
    assert any(token.kind == 173 and token.amount == math.log1p(3)
               for token in tokens)
    assert any(token.kind == 174 and token.amount == math.log1p(1)
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(REPTOMANCER_VARIANTS[2]).shape == (64,)


def test_reptomancer_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_reptomancer(21)
