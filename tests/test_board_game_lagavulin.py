"""Lagavulin's opening and attack/Weak/Strength cycles across ascensions."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.enemies import ENEMIES, LAGAVULIN
from spire_rl.game.content.board_game.enemies.lagavulin import make_lagavulin


def _combat(ascension: int):
    return new_game(deck=(), player_hp=30, enemy=make_lagavulin(ascension))


def test_sleeping_lagavulin_waits_then_attacks_twice_and_siphons() -> None:
    state = _combat(0)
    assert (state.enemy_hp, state.enemy_attack) == (22, 0)
    after_sleep = step(state, EndTurn())
    assert (after_sleep.player_hp, after_sleep.enemy_attack) == (30, 4)
    after_first_attack = step(after_sleep, EndTurn())
    assert (after_first_attack.player_hp, after_first_attack.enemy_attack) == (26, 4)
    after_second_attack = step(after_first_attack, EndTurn())
    assert (after_second_attack.player_hp, after_second_attack.enemy_attack) == (22, 0)
    after_siphon = step(after_second_attack, EndTurn())
    assert (after_siphon.player_weak, after_siphon.enemy_strength,
            after_siphon.enemy_attack) == (2, 1, 5)


def test_damage_before_sleep_changes_intent_to_stunned_without_extra_turn() -> None:
    state = new_game(deck=(STRIKE_RED.key,),
                     cards={STRIKE_RED.key: STRIKE_RED}, hand_size=1,
                     player_hp=30, enemy=LAGAVULIN)
    hit = step(state, PlayCard(0))
    assert hit.enemy_hp == 21
    assert hit.enemy_override_move.key == "stunned"
    after_stun = step(hit, EndTurn())
    assert after_stun.player_hp == 30
    assert after_stun.enemy_attack == 4


def test_blocked_attack_does_not_wake_sleeping_lagavulin() -> None:
    state = new_game(deck=(STRIKE_RED.key,),
                     cards={STRIKE_RED.key: STRIKE_RED}, hand_size=1,
                     enemy=LAGAVULIN)
    state.enemy_block = 1
    hit = step(state, PlayCard(0))
    assert (hit.enemy_hp, hit.enemy_block, hit.enemy_override_move) == (
        22, 0, None)
    after_sleep = step(hit, EndTurn())
    assert (after_sleep.player_hp, after_sleep.enemy_attack) == (30, 4)


def test_higher_ascensions_open_with_weak_and_shift_strength_timing() -> None:
    a1 = _combat(1)
    assert a1.enemy_hp == 22
    a1_debuff = step(a1, EndTurn())
    assert (a1_debuff.player_weak, a1_debuff.enemy_strength,
            a1_debuff.enemy_attack) == (2, 0, 4)
    a1_first = step(a1_debuff, EndTurn())
    assert a1_first.enemy_strength == 0
    a1_second = step(a1_first, EndTurn())
    assert (a1_second.enemy_strength, a1_second.enemy_attack) == (1, 0)

    a12 = _combat(12)
    assert a12.enemy_hp == 24
    a12_first = step(step(a12, EndTurn()), EndTurn())
    assert (a12_first.enemy_strength, a12_first.enemy_attack) == (1, 5)
    assert make_lagavulin(18) == make_lagavulin(12)
    with pytest.raises(ValueError, match="ascension"):
        make_lagavulin(21)


def test_ascension_twelve_strength_applies_after_attack_and_cycle_repeats() -> None:
    state = _combat(12)
    siphon = step(state, EndTurn())
    assert (siphon.player_weak, siphon.enemy_attack) == (2, 4)
    siphon.block = 4
    first = step(siphon, EndTurn())
    assert (first.player_hp, first.block, first.enemy_strength,
            first.enemy_attack) == (30, 0, 1, 5)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_strength, second.enemy_attack) == (
        25, 1, 0)
    next_siphon = step(second, EndTurn())
    assert (next_siphon.player_weak, next_siphon.enemy_attack) == (3, 5)


def test_lagavulin_registry_and_model_inputs_include_phase_and_effects() -> None:
    assert ENEMIES[LAGAVULIN.key] is LAGAVULIN
    tokens = mechanic_tokens(LAGAVULIN)
    assert any(token.trigger == Trigger.ENEMY_HP_LOST
               and token.resource == Resource.ENEMY_PHASE for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH for token in tokens)
    for ascension in (0, 1, 12):
        variant = make_lagavulin(ascension)
        assert all(effect.target == Target.ALL_PLAYERS
                   for move in variant.scripted_moves
                   for effect in move.effects
                   if effect.type in (EffectType.DEAL_DAMAGE,
                                      EffectType.APPLY_WEAK))
        assert any(token.target == Target.ALL_PLAYERS
                   and token.effect_type == EffectType.APPLY_WEAK
                   for token in mechanic_tokens(variant))


def test_lagavulin_encoder_links_wake_and_combat_quantities() -> None:
    tokens = mechanic_tokens(LAGAVULIN)
    assert any(token.trigger == Trigger.ENEMY_HP_LOST
               and token.resource == Resource.ENEMY_PHASE for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(4) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_WEAK
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
