"""Explosive is a visible countdown; the enemy move supplies the blast."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.powers import EXPLOSIVE, POWERS
from spire_rl.game.engine import _resolve


def test_explosive_counts_down_without_dealing_damage_itself():
    assert POWERS[EXPLOSIVE.key] is EXPLOSIVE
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 3, Target.ENEMY,
                           power=EXPLOSIVE))
    assert state.enemy_power_stacks[EXPLOSIVE.key] == 3
    state = step(state, EndTurn())
    assert (state.enemy_power_stacks[EXPLOSIVE.key], state.player_hp) == (2, 30)
    state = step(state, EndTurn())
    assert (state.enemy_power_stacks[EXPLOSIVE.key], state.player_hp) == (1, 30)


def test_explosive_power_encodes_countdown():
    tokens = mechanic_tokens(EXPLOSIVE)
    assert any(token.kind == 144 and token.resource == Resource.TURN_NUMBER
               for token in tokens)
