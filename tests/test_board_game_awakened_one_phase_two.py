"""Pinned source: Bestiary-Monsters.json BGAwakenedOne2."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.enemies import (
    AWAKENED_ONE_PHASE_TWO_VARIANTS, ENEMIES)
from spire_rl.game.content.board_game.enemies.awakened_one_phase_two import (
    make_awakened_one_phase_two)
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,first_hit", ((0, 7), (10, 6)))
def test_phase_two_printed_moves_and_area_targets(ascension, first_hit):
    enemy = make_awakened_one_phase_two(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == 50
    assert [move.key for move in enemy.scripted_moves] == [
        "dark_echo", "sludge", "double_tackle",
    ]
    assert enemy.scripted_moves[0].effects[0].amount == first_hit
    assert all(effect.target == Target.ALL_PLAYERS
               for move in enemy.scripted_moves for effect in move.effects
               if effect.type in (EffectType.DEAL_DAMAGE,
                                  EffectType.ADD_TO_DISCARD))
    state = new_game(deck=(), enemy=enemy, player_hp=40)
    state = step(state, EndTurn())
    assert state.player_hp == 40 - first_hit
    state.cards["filler"] = CardDefinition("filler", 0, ())
    state.draw_pile = ["filler"] * 10
    state = step(state, EndTurn())
    assert state.player_hp == 36 - first_hit
    assert state.discard_pile.count("BGVoidCard") == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength, state.enemy_move_index) == (
        30 - first_hit, 1, 0)


def test_phase_two_rebirth_counts_current_powers_when_summoned():
    source = EnemyDefinition("source", 10, 0)
    state = new_game(deck=(), enemy=source)
    state.powers_played_this_combat = 5
    state.active_powers = ["still_active", "another_active"]
    _resolve(state, Effect(EffectType.SUMMON_ENEMY, 1, Target.SELF,
                           enemy=AWAKENED_ONE_PHASE_TWO_VARIANTS[1]))
    assert state.enemy_members[1].strength == 2
    assert state.enemy_strength == 0
    assert not AWAKENED_ONE_PHASE_TWO_VARIANTS[0].prebattle_effects
    tokens = mechanic_tokens(AWAKENED_ONE_PHASE_TWO_VARIANTS[1])
    assert any(token.resource == Resource.PLAYER_POWERS_IN_PLAY
               and token.amount == math.log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(AWAKENED_ONE_PHASE_TWO_VARIANTS[1]).shape == (64,)


def test_phase_two_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_awakened_one_phase_two(21)
