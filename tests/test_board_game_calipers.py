import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Trigger, UseRelic,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.relics import CALIPERS, RELICS


def test_calipers_keeps_leftover_block_once_after_enemy_attack():
    assert RELICS[CALIPERS.key] is CALIPERS
    state = new_game(deck=(), relics=(CALIPERS,), enemy_attack=2)
    state.block = 5
    assert UseRelic(0) in legal_actions(state)
    activated = step(state, UseRelic(0))
    assert activated.block == 5
    assert activated.block_retention_turns == 1
    assert UseRelic(0) not in legal_actions(activated)
    next_turn = step(activated, EndTurn())
    assert (next_turn.block, next_turn.player_hp) == (3, state.player_hp)
    following = step(next_turn, EndTurn())
    assert following.block == 0
    assert following.player_hp == state.player_hp


def test_calipers_encoder_keeps_duration_and_block_resource():
    tokens = mechanic_tokens(CALIPERS)
    assert any(token.effect_type == EffectType.GAIN_BLOCK_RETENTION and
               token.resource == Resource.PLAYER_BLOCK and
               token.trigger == Trigger.TURN_START and
               token.amount == math.log1p(1) for token in tokens)


def test_calipers_does_not_preserve_block_consumed_by_enemy_attack():
    state = new_game(deck=(), relics=(CALIPERS,), enemy_attack=3)
    state.block = 2
    activated = step(state, UseRelic(0))
    next_turn = step(activated, EndTurn())
    assert (next_turn.player_hp, next_turn.block) == (29, 0)
    assert next_turn.block_retention_turns == 0
