"""Pinned sources: monsters/bgcity/BGHealer.java and BGTheCity.java."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, EnemyDefinition, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, HEALER_VARIANTS
from spire_rl.game.content.board_game.enemies.healer import make_healer
from spire_rl.game.definitions import EffectType
from spire_rl.game.engine import _set_enemy_move_for_roll


def test_healer_source_patterns_are_registered():
    assert {enemy.key for enemy in HEALER_VARIANTS} <= ENEMIES.keys()
    assert [enemy.hp for enemy in HEALER_VARIANTS] == [12, 12]
    assert [[move.key for move in enemy.moves] for enemy in HEALER_VARIANTS] == [
        ["heal_all", "attack_weak", "strength_all"],
        ["attack_weak", "strength_all", "heal_all"],
    ]
    with pytest.raises(ValueError, match="unsupported"):
        make_healer("SH2")


def test_healer_attacks_and_weakens_player():
    state = new_game(deck=(), enemy=HEALER_VARIANTS[0], player_hp=20)
    _set_enemy_move_for_roll(state, 3)
    result = step(state, EndTurn())
    assert result.player_hp == 18
    assert result.player_weak == 1


def test_healer_heals_and_strengthens_living_allies():
    state = new_game(deck=(), enemies=(HEALER_VARIANTS[0],
                                       EnemyDefinition("test_partner", 15, 0)))
    state.enemy_hp = 8
    state.switch_enemy(1)
    state.enemy_hp = 10
    state.switch_enemy(0)
    _set_enemy_move_for_roll(state, 1)
    healed = step(state, EndTurn())
    assert healed.enemy_hp == 11
    healed.switch_enemy(1)
    assert healed.enemy_hp == 13
    healed.switch_enemy(0)
    _set_enemy_move_for_roll(healed, 5)
    strengthened = step(healed, EndTurn())
    assert strengthened.enemy_strength == 1
    strengthened.switch_enemy(1)
    assert strengthened.enemy_strength == 1


def test_healer_strength_move_acts_after_ally_attack():
    ally = EnemyDefinition("healer_attacking_ally", 10, 2)
    state = new_game(deck=(), enemies=(HEALER_VARIANTS[0], ally), player_hp=30)
    _set_enemy_move_for_roll(state, 5)
    after = step(state, EndTurn())
    assert after.player_hp == 28
    after.switch_enemy(1)
    assert after.enemy_strength == 1


def test_healer_model_inputs_distinguish_damage_weak_heal_and_strength():
    tokens = mechanic_tokens(HEALER_VARIANTS[0])
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_WEAK for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.target == Target.ALL_ENEMIES
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ALL_ENEMIES for token in tokens)
    assert all(sum(move.acts_last for move in enemy.moves) == 1
               for enemy in HEALER_VARIANTS)
    assert any(token.kind == 296 for token in tokens)


@pytest.mark.parametrize("healer,heal_roll", (
    (HEALER_VARIANTS[0], 1), (HEALER_VARIANTS[1], 5),
))
def test_healer_both_patterns_heal_each_living_enemy_to_own_maximum(
        healer, heal_roll):
    ally = EnemyDefinition("healer-cap-ally", 14, 0)
    state = new_game(deck=(), enemies=(healer, ally))
    state.enemy_hp = 11
    state.switch_enemy(1)
    state.enemy_hp = 8
    state.switch_enemy(0)
    _set_enemy_move_for_roll(state, heal_roll)
    healed = step(state, EndTurn())
    assert healed.enemy_hp == 12
    assert healed.enemy_members[1].hp == 11
