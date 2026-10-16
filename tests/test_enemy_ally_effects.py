"""Enemy ally effects share the normal HP, Block, and Strength rules."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType,
                           EndTurn, EnemyDefinition, Target, new_game, step)
from spire_rl.game.definitions import EnemyMove
from spire_rl.game.engine import _resolve


HEAL_ALL = CardDefinition("enemy_heal_all_test", 0, (
    Effect(EffectType.HEAL, 3, Target.ALL_ENEMIES),
))
STRENGTHEN_ALL = CardDefinition("enemy_strength_all_test", 0, (
    Effect(EffectType.GAIN_STRENGTH, 2, Target.ALL_ENEMIES),
))
PROTECT_OTHERS = CardDefinition("enemy_protect_test", 0, (
    Effect(EffectType.GAIN_BLOCK, 3, Target.OTHER_ENEMIES),
))


def _state():
    state = new_game(deck=(), enemies=(EnemyDefinition("support", 8, 0),
                                      EnemyDefinition("partner", 10, 0)))
    state.enemy_hp = 7
    state.switch_enemy(1)
    state.enemy_hp = 4
    state.switch_enemy(0)
    return state


def test_heal_all_caps_each_enemy_at_its_own_max_hp():
    state = _state()
    _resolve(state, HEAL_ALL.effects[0])
    assert state.enemy_hp == 8
    state.switch_enemy(1)
    assert state.enemy_hp == 7


def test_strength_all_and_other_enemy_block_are_independent():
    state = _state()
    _resolve(state, STRENGTHEN_ALL.effects[0])
    _resolve(state, PROTECT_OTHERS.effects[0])
    assert (state.enemy_strength, state.enemy_block) == (2, 0)
    state.switch_enemy(1)
    assert (state.enemy_strength, state.enemy_block) == (2, 3)


def test_ally_effects_have_distinct_targets_and_amounts_in_model_input():
    assert any(token.target == Target.ALL_ENEMIES
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(HEAL_ALL)
               if token.effect_type == EffectType.HEAL)
    assert any(token.target == Target.OTHER_ENEMIES
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(PROTECT_OTHERS)
               if token.effect_type == EffectType.GAIN_BLOCK)


def test_ally_block_survives_the_recipients_turn_until_next_group_round():
    protector = EnemyDefinition("protector", 8, 0, moves=(
        EnemyMove("protect", (1, 2, 3, 4, 5, 6), (
            Effect(EffectType.GAIN_BLOCK, 3, Target.OTHER_ENEMIES),
        )),
    ))
    partner = EnemyDefinition("partner", 8, 0)
    state = new_game(deck=(), enemies=(protector, partner))
    protected = step(state, EndTurn())
    protected.switch_enemy(1)
    assert protected.enemy_block == 3
    protected.switch_enemy(0)
    next_round = step(protected, EndTurn())
    next_round.switch_enemy(1)
    assert next_round.enemy_block == 3
