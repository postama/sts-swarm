import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, LEAP


def test_leap_grants_two_block_for_one_energy():
    state = new_game(deck=(LEAP.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (2, 2)


def test_source_leap_upgrade_encodes_any_player_block():
    for card, block in ((LEAP, 2), (LEAP.upgrade, 3)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert (result.block, result.energy) == (block + 1, 2)
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(block)
                   for token in mechanic_tokens(card))
