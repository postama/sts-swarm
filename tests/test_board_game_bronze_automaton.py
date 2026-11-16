"""Pinned sources: BGBronzeAutomaton.java, BGBronzeOrb.java, BGTheCity.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.enemies import (BRONZE_AUTOMATON_VARIANTS,
                                                      ENEMIES)
from spire_rl.game.content.board_game.enemies.bronze_automaton import (
    make_bronze_automaton)


def test_automaton_source_hp_and_move_order():
    assert {enemy.key for enemy in BRONZE_AUTOMATON_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in BRONZE_AUTOMATON_VARIANTS] == [55, 60]
    assert [move.key for move in BRONZE_AUTOMATON_VARIANTS[0].scripted_moves] == [
        "boost", "flail", "boost_cleanse", "hyper_beam",
    ]
    assert [move.effects[0].amount for move in
            (BRONZE_AUTOMATON_VARIANTS[0].scripted_moves[3],
             BRONZE_AUTOMATON_VARIANTS[1].scripted_moves[3])] == [7, 9]
    assert all(effect.target == Target.ALL_PLAYERS
               for enemy in BRONZE_AUTOMATON_VARIANTS
               for move in (enemy.scripted_moves[1], enemy.scripted_moves[3])
               for effect in move.effects)
    with pytest.raises(ValueError, match="ascension"):
        make_bronze_automaton(-1)


def test_automaton_opens_with_one_orb_from_source_pool():
    state = new_game(seed=3, deck=(), enemy=BRONZE_AUTOMATON_VARIANTS[0])
    assert len(state.enemy_members) == 2
    assert state.enemy_members[1].definition.key.startswith("BGBronzeOrb_")
    assert state.enemy_members[1].hp == 19
    assert state.enemy_members[1].summoner_index == 0
    assert len(state.summon_pools["bronze_orb"]) == 3


def test_automaton_defeat_waits_for_summoned_orb():
    finisher = CardDefinition("automaton_test_finisher", 0, (
        Effect(EffectType.DEAL_DAMAGE, 100, Target.ENEMY),
    ))
    state = new_game(seed=3, deck=(), cards={finisher.key: finisher},
                     enemy=BRONZE_AUTOMATON_VARIANTS[0])
    state.hand = [finisher.key]
    parent_defeated = step(state, PlayCard(0, enemy_index=0))
    assert parent_defeated.enemy_members[0].hp == 0
    assert parent_defeated.living_enemy_indices() == (1,)
    assert not parent_defeated.terminal
    parent_defeated.hand = [finisher.key]
    won = step(parent_defeated, PlayCard(0, enemy_index=1))
    assert won.terminal and won.winner == "player"


def test_automaton_cycle_uses_strength_multihit_and_cleanse():
    state = new_game(seed=3, deck=(), enemy=BRONZE_AUTOMATON_VARIANTS[0],
                     player_hp=40)
    state.switch_enemy(1)
    state.enemy_hp = 0  # The player may defeat the opening Orb first.
    state.switch_enemy(0)
    state.enemy_weak = 2
    state.enemy_vulnerable = 1
    boost = step(state, EndTurn())
    assert (boost.player_hp, boost.enemy_strength, boost.enemy_weak) == (40, 1, 2)
    flail = step(boost, EndTurn())
    assert flail.player_hp == 38  # Weak reduces each 2-damage hit to one.
    cleanse = step(flail, EndTurn())
    assert (cleanse.enemy_strength, cleanse.enemy_weak,
            cleanse.enemy_vulnerable) == (2, 0, 0)
    beam = step(cleanse, EndTurn())
    assert beam.player_hp == 29
    assert beam.enemy_move_index == 0


def test_ascension_ten_opening_also_cleanses_weak_and_vulnerable():
    state = new_game(deck=(), enemy=BRONZE_AUTOMATON_VARIANTS[1])
    state.switch_enemy(1)
    state.enemy_hp = 0
    state.switch_enemy(0)
    state.enemy_weak = 2
    state.enemy_vulnerable = 1
    result = step(state, EndTurn())
    assert (result.enemy_weak, result.enemy_vulnerable,
            result.enemy_strength) == (0, 0, 1)


def test_automaton_model_input_includes_spawn_cleanse_and_damage():
    tokens = mechanic_tokens(BRONZE_AUTOMATON_VARIANTS[1])
    assert any(token.effect_type == EffectType.SUMMON_ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.CLEAR_WEAK
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.amount == math.log1p(9) for token in tokens)
    assert SemanticEntityEncoder()(BRONZE_AUTOMATON_VARIANTS[1]).shape == (64,)
