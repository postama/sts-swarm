import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardTag, EffectType, EndTurn, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED


def test_defend_red():
    state = new_game(deck=(DEFEND_RED.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_RED.cost == 1
    assert DEFEND_RED.tags == (CardTag.STARTER_DEFEND,)
    assert result.block == 1
    assert result.energy == 2


def test_upgraded_red_defend_grants_two_block():
    upgraded = DEFEND_RED.upgraded()
    assert upgraded.tags == (CardTag.STARTER_DEFEND,)
    assert DEFEND_RED.effects[0].target == Target.SELF
    assert upgraded.effects[0].target == Target.ANY_PLAYER
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1,
                     enemy_attack=2)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)
    blocked = step(result, EndTurn())
    assert blocked.player_hp == result.player_hp


def test_red_defend_upgrade_encodes_any_player_block_amount():
    tokens = mechanic_tokens(DEFEND_RED.upgraded())
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ANY_PLAYER
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(2) for token in tokens)
