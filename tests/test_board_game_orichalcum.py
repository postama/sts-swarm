import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Resource, Trigger, UseRelic,
                           new_game, step)
from spire_rl.game.content.board_game.relics import CALIPERS, ORICHALCUM, RELICS


def test_orichalcum_grants_one_block_only_when_unblocked():
    state = new_game(relics=(ORICHALCUM,), enemy_attack=2)
    assert step(state, EndTurn()).player_hp == 29
    state.block = 1
    assert step(state, EndTurn()).player_hp == 29
    state.block = 2
    assert step(state, EndTurn()).player_hp == 30


def test_orichalcum_block_can_be_retained_by_calipers_once():
    assert RELICS[ORICHALCUM.key] is ORICHALCUM
    state = new_game(deck=(), relics=(ORICHALCUM, CALIPERS), enemy_attack=0)
    activated = step(state, UseRelic(1))
    next_turn = step(activated, EndTurn())
    assert next_turn.block == 1
    following = step(next_turn, EndTurn())
    assert following.block == 0
    tokens = mechanic_tokens(ORICHALCUM)
    assert any(token.trigger == Trigger.END_TURN for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_BLOCK_IF_NO_BLOCK
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(1) for token in tokens)
