import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.dazed import CARD as DAZED
from spire_rl.game.definitions import ScriptedEnemyMove


POWER = PowerDefinition("test-painful-hit", (), (
    TriggeredEffect(Trigger.ENEMY_HP_DAMAGE_DEALT, 1.0, (
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
    )),
))
ENEMY = EnemyDefinition("hit-power", hp=5, attack=0, prebattle_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER),
), scripted_moves=(ScriptedEnemyMove("two_hits", (
    Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY, power=POWER),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    Effect(EffectType.APPLY_POWER, 1, Target.ENEMY, power=POWER),
    Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
)),))


def test_remove_and_reapply_enemy_power_between_hits():
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY)
    after = step(state, EndTurn())
    assert (after.player_hp, after.hand.count("BGDazed"), after.enemy_power_stacks) == (
        28, 1, {POWER.key: 1})
    assert state.enemy_power_stacks == {POWER.key: 1}
    tokens = mechanic_tokens(ENEMY)
    assert any(token.effect_type == EffectType.REMOVE_POWER for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_HP_DAMAGE_DEALT for token in tokens)


def test_power_only_triggers_when_attack_damages_hp():
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY)
    state.block = 2
    after = step(state, EndTurn())
    assert (after.player_hp, after.hand.count("BGDazed")) == (30, 0)


def test_removing_power_with_stack_effects_is_rejected():
    stacked = PowerDefinition("stacked", (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    with pytest.raises(ValueError, match="trigger-only"):
        Effect(EffectType.REMOVE_POWER, 0, Target.SELF, power=stacked)
