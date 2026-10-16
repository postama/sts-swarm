"""Shared group revival waits until round end and needs a surviving ally."""

import math

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PlayCard, PowerDefinition, Resource,
                           Target, Trigger, new_game, step)


REGROW = PowerDefinition("test_regrow", (), revive_if_group_survives_hp=4)
STRIKE = CardDefinition("test_regrow_strike", 1, (
    Effect(EffectType.DEAL_DAMAGE, 3, Target.ENEMY),
))
GROUP = tuple(EnemyDefinition(f"regrow_{index}", 8, 0,
                              prebattle_effects=(Effect(
                                  EffectType.APPLY_POWER, 1, Target.ENEMY,
                                  power=REGROW),),
                              revival_group="test_group")
              for index in range(2))


def _state():
    state = new_game(deck=(), cards={STRIKE.key: STRIKE}, enemies=GROUP)
    state.hand = [STRIKE.key]
    state.enemy_hp = 3
    return state


def test_half_dead_member_revives_after_surviving_ally_turn():
    state = _state()
    state.enemy_strength = 2
    down = step(state, PlayCard(0))
    assert (down.enemy_hp, down.enemy_half_dead, down.enemy_strength) == (0, True, 0)
    assert not down.terminal
    assert REGROW.key not in down.enemy_power_stacks
    revived = step(down, EndTurn())
    assert (revived.enemy_hp, revived.enemy_half_dead,
            revived.enemy_death_triggered) == (4, False, False)
    assert revived.enemy_power_stacks[REGROW.key] == 1
    revived.hand = [STRIKE.key]
    revived.enemy_hp = 3
    again = step(revived, PlayCard(0))
    assert again.enemy_half_dead


def test_group_stays_defeated_when_last_member_falls():
    down = step(_state(), PlayCard(0))
    down.hand = [STRIKE.key]
    down.switch_enemy(1)
    down.enemy_hp = 3
    down.switch_enemy(0)
    finished = step(down, PlayCard(0, enemy_index=1))
    assert finished.terminal and finished.winner == "player"
    assert finished.enemy_hp == 0 and finished.enemy_half_dead
    finished.switch_enemy(1)
    assert finished.enemy_hp == 0


def test_group_revival_model_tokens_preserve_hp_and_timing():
    tokens = mechanic_tokens(REGROW)
    assert any(token.kind == 163 and token.trigger == Trigger.ROUND_END
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(4) for token in tokens)
    assert any(token.kind == 164 and token.resource == Resource.LIVING_ENEMIES
               for token in tokens)
    assert SemanticEntityEncoder()(REGROW).shape == (64,)
