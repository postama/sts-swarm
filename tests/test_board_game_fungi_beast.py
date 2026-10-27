"""Pinned source: monsters/bgexordium/BGFungiBeast.java and BoardGame.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, Resource, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, FUNGI_BEAST_VARIANTS
from spire_rl.game.content.board_game.enemies.fungi_beast import make_fungi_beast
from spire_rl.game.engine import _set_enemy_move_for_roll


STRIKE = CardDefinition("fungi_test_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),
))


def test_fungi_beast_patterns_and_stats_match_source():
    assert {enemy.key for enemy in FUNGI_BEAST_VARIANTS} <= ENEMIES.keys()
    assert [(enemy.key, enemy.hp) for enemy in FUNGI_BEAST_VARIANTS] == [
        ("BGFungiBeast_21S", 5), ("BGFungiBeast_S21", 5),
        ("BGFungiBeast_s2!", 6),
    ]
    assert [[move.key for move in enemy.moves] for enemy in FUNGI_BEAST_VARIANTS] == [
        ["bite", "power_up", "grow"],
        ["grow", "bite", "power_up"],
        ["grow", "bite", "power_up"],
    ]
    with pytest.raises(ValueError, match="unsupported"):
        make_fungi_beast("21S", summoned=True)


def test_fungi_beast_grow_and_attack_buff_follow_roll():
    enemy = FUNGI_BEAST_VARIANTS[0]
    state = new_game(deck=(), enemy=enemy, player_hp=20)
    _set_enemy_move_for_roll(state, 5)
    grown = step(state, EndTurn())
    assert (grown.enemy_strength, grown.player_hp) == (2, 20)
    _set_enemy_move_for_roll(grown, 3)
    attacked = step(grown, EndTurn())
    assert (attacked.player_hp, attacked.enemy_strength) == (17, 3)


@pytest.mark.parametrize("pattern,summoned,expected", (
    ("21S", False, ((18, 0), (19, 1), (20, 2))),
    ("S21", False, ((20, 2), (18, 0), (19, 1))),
    ("s2!", True, ((20, 1), (18, 0), (19, 1))),
))
def test_fungi_beast_each_die_pair_selects_source_move(
        pattern, summoned, expected):
    enemy = make_fungi_beast(pattern, summoned=summoned)
    for pair_index, outcome in enumerate(expected):
        for roll in (pair_index * 2 + 1, pair_index * 2 + 2):
            state = new_game(deck=(), enemy=enemy, player_hp=20)
            _set_enemy_move_for_roll(state, roll)
            result = step(state, EndTurn())
            assert (result.player_hp, result.enemy_strength) == outcome


def test_fungi_beast_area_power_up_differs_from_summoned_single_target():
    area = make_fungi_beast("21S")
    single = make_fungi_beast("s2!", summoned=True)
    assert area.moves[1].effects[0].target == Target.ALL_PLAYERS
    assert single.moves[2].effects[0].target == Target.PLAYER

    state = new_game(deck=(), enemy=area, player_hp=20)
    _set_enemy_move_for_roll(state, 3)
    result = step(state, EndTurn())
    assert (result.player_hp, result.enemy_strength) == (19, 1)

    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               for token in mechanic_tokens(area))


def test_fungi_beast_death_spore_cloud_hits_player_while_ally_lives():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=(
        FUNGI_BEAST_VARIANTS[0], EnemyDefinition("ally", 5, 0)))
    state.hand = [STRIKE.key]
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 0
    assert result.player_vulnerable == 1


def test_fungi_beast_encoder_includes_growth_and_conditional_death():
    tokens = mechanic_tokens(FUNGI_BEAST_VARIANTS[0])
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.PLAYER
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_DEFEATED for token in tokens)
    assert any(token.kind == 162 and token.resource == Resource.LIVING_ENEMIES
               for token in tokens)
    summoned_tokens = mechanic_tokens(FUNGI_BEAST_VARIANTS[2])
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in summoned_tokens)
