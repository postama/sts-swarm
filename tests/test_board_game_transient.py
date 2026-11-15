"""Transient's attack escalation, Shift, and four-turn expiration."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import Effect, EffectType, EndTurn, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, TRANSIENT
from spire_rl.game.content.board_game.enemies.transient import FADING
from spire_rl.game.content.board_game.powers import SHIFTING
from spire_rl.game.engine import _resolve


def test_transient_attacks_then_fades_after_fourth_turn():
    state = new_game(deck=(), enemy=TRANSIENT, player_hp=60)
    assert state.enemy_hp == 99
    assert (state.enemy_power_stacks[FADING.key],
            state.enemy_power_stacks[SHIFTING.key]) == (4, 1)
    assert state.enemy_attack == 6
    for index, (damage, next_attack) in enumerate(((6, 9), (9, 12),
                                                     (12, 15), (15, 15)), start=1):
        state = step(state, EndTurn())
        assert state.player_hp == 60 - sum((6, 9, 12, 15)[:index])
        assert state.enemy_attack == next_attack
        if index < 4:
            assert state.enemy_hp == 99
            assert state.enemy_power_stacks[FADING.key] == 4 - index
        else:
            assert (state.enemy_hp, state.winner) == (0, "player")
            assert FADING.key not in state.enemy_power_stacks


def test_transient_shift_block_absorbs_part_of_next_attack():
    state = new_game(deck=(), enemy=TRANSIENT, player_hp=30)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY))
    assert (state.enemy_hp, state.block) == (95, 4)
    result = step(state, EndTurn())
    assert result.player_hp == 28


def test_transient_encodes_script_duration_shift_and_fading():
    assert ENEMIES[TRANSIENT.key] is TRANSIENT
    tokens = mechanic_tokens(TRANSIENT)
    assert sum(token.kind == 22 for token in tokens) == 4
    assert any(token.kind == 109 and token.trigger == Trigger.ENEMY_TURN_END
               for token in tokens)
    assert any(token.trigger == Trigger.ENEMY_DAMAGE_HP_LOST for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.PLAYER for token in tokens)
