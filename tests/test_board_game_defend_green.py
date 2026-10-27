import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardTag, EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_GREEN


def test_defend_green():
    state = new_game(deck=(DEFEND_GREEN.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert DEFEND_GREEN.cost == 1
    assert DEFEND_GREEN.tags == (CardTag.STARTER_DEFEND,)
    assert result.block == 1
    assert result.energy == 2


def test_upgraded_green_defend_grants_two_block():
    upgraded = DEFEND_GREEN.upgraded()
    assert upgraded.tags == (CardTag.STARTER_DEFEND,)
    assert DEFEND_GREEN.effects[0].target == Target.SELF
    assert upgraded.effects[0].target == Target.ANY_PLAYER
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)


def test_green_defend_upgrade_encodes_any_player_block():
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ANY_PLAYER
               and token.resource == Resource.PLAYER_BLOCK
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(DEFEND_GREEN.upgraded()))
