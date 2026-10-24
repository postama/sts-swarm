"""Beat of Death damages the player before the Heart's chosen move."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.powers import BEAT_OF_DEATH, POWERS
from spire_rl.game.content.board_game.powers.beat_of_death import HARD_POWER
from spire_rl.game.definitions import DamageKind, EnemyDefinition
from spire_rl.game.engine import _resolve


ENEMY = EnemyDefinition("test-beat-of-death-enemy", 20, 2, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=BEAT_OF_DEATH),
))


def test_beat_damage_occurs_before_attack_and_ignores_strength():
    state = new_game(deck=(), enemy=ENEMY)
    state.enemy_strength = 2
    state.block = 1
    result = step(state, EndTurn())
    assert (result.player_hp, result.block) == (26, 0)


def test_standard_beat_stacks_cap_at_three():
    state = new_game(deck=(), enemy=ENEMY)
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.ENEMY,
                           power=BEAT_OF_DEATH))
    assert state.enemy_power_stacks[BEAT_OF_DEATH.key] == 3
    state.enemy_attack = 0
    result = step(state, EndTurn())
    assert result.player_hp == 27


def test_higher_difficulty_beat_stacks_cap_at_five():
    state = new_game(deck=(), enemy=ENEMY)
    _resolve(state, Effect(EffectType.APPLY_POWER, 5, Target.ENEMY,
                           power=HARD_POWER))
    assert state.enemy_power_stacks[HARD_POWER.key] == 5
    assert HARD_POWER.max_stacks == 5


def test_beat_is_registered_and_encodes_enemy_turn_thorns():
    assert POWERS[BEAT_OF_DEATH.key] is BEAT_OF_DEATH
    tokens = mechanic_tokens(BEAT_OF_DEATH)
    assert any(token.trigger == Trigger.ENEMY_TURN for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert SemanticEntityEncoder()(BEAT_OF_DEATH).shape == (64,)
