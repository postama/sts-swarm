"""Pinned source: BGTheCollector.java and BGTorchHead.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, THE_COLLECTOR_VARIANTS
from spire_rl.game.content.board_game.enemies.the_collector import make_the_collector
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,hp,rake,burns", (
    (0, 57, 5, 2), (10, 60, 6, 3),
))
def test_collector_source_values_and_scripted_cycle(ascension, hp, rake, burns):
    enemy = make_the_collector(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == hp
    assert [move.key for move in enemy.scripted_moves] == [
        "summon", "fireball_buff", "rake", "mega_debuff",
        "summon_again", "fireball_buff_again", "rake_again",
    ]
    assert enemy.scripted_loop_start == 4
    assert enemy.scripted_moves[2].effects[0].amount == rake
    assert all(move.effects[0].target == Target.ALL_PLAYERS
               for move in (enemy.scripted_moves[index]
                            for index in (1, 2, 5, 6)))
    assert enemy.scripted_moves[3].effects[0].amount == 2
    assert enemy.scripted_moves[3].effects[1].amount == 2
    assert enemy.scripted_moves[3].effects[2].amount == burns


def test_collector_summons_buffs_and_uses_debuff_once():
    state = new_game(deck=(), enemy=THE_COLLECTOR_VARIANTS[0],
                     player_hp=200)
    state = step(state, EndTurn())
    assert state.enemy_move_index == 1
    assert [(member.definition.key, member.summon_slot)
            for member in state.enemy_members[1:]] == [
                ("BGTorchHead", 0), ("BGTorchHead", 1)]
    state = step(state, EndTurn())
    assert state.player_hp == 193  # fireball 3, two buffed Torch Heads for 2 each
    assert state.enemy_strength == 1
    assert [member.strength for member in state.enemy_members[1:]] == [1, 1]
    state = step(state, EndTurn())
    assert state.player_hp == 183  # rake 6, two Torch Heads for 2 each
    state = step(state, EndTurn())
    assert state.player_weak == 2
    assert sum(pile.count("BGDazed") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 2
    assert sum(pile.count("BGBurn") for pile in
               (state.hand, state.draw_pile, state.discard_pile)) == 2
    assert state.enemy_move_index == 4
    for _ in range(4):
        state = step(state, EndTurn())
    assert state.enemy_move_index == 5  # repeating cycle omits mega debuff


def test_collector_refills_only_defeated_torch_head_slot():
    state = new_game(deck=(), enemy=THE_COLLECTOR_VARIANTS[0],
                     player_hp=200)
    state = step(state, EndTurn())
    state.switch_enemy(1)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 9, Target.ENEMY))
    state.switch_enemy(0)
    for _ in range(4):
        state = step(state, EndTurn())
    assert state.enemy_move_index == 5
    assert [(member.summon_slot, member.hp)
            for member in state.enemy_members[1:]] == [(0, 0), (1, 9), (0, 9)]


def test_collector_defeat_waits_for_both_torch_heads():
    finisher = CardDefinition("collector_test_finisher", 0, (
        Effect(EffectType.DEAL_DAMAGE, 100, Target.ENEMY),
    ))
    state = step(new_game(deck=(), cards={finisher.key: finisher},
                          enemy=THE_COLLECTOR_VARIANTS[0], player_hp=100),
                 EndTurn())
    assert state.player_hp == 100  # newly summoned Torch Heads wait until next turn
    for target in (0, 1, 2):
        state.hand = [finisher.key]
        state = step(state, PlayCard(0, enemy_index=target))
        assert state.terminal == (target == 2)
    assert state.winner == "player"


def test_collector_model_inputs_include_repeated_loop_and_statuses():
    tokens = mechanic_tokens(THE_COLLECTOR_VARIANTS[1])
    assert any(token.kind == 34 and token.amount == math.log1p(5)
               for token in tokens)
    assert any(token.kind == 170 and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.PLAYER for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ALL_ENEMIES for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(THE_COLLECTOR_VARIANTS[1]).shape == (64,)


def test_collector_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_the_collector(21)
