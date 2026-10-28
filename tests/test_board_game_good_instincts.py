import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, GOOD_INSTINCTS


def test_good_instincts_grants_block_at_zero_cost():
    state = new_game(deck=(GOOD_INSTINCTS.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.block, result.energy) == (1, 3)


def test_source_good_instincts_upgrade_and_any_player_target():
    for card, block in ((GOOD_INSTINCTS, 1), (GOOD_INSTINCTS.upgrade, 2)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        state.player_dexterity = 1
        result = step(state, PlayCard(0))
        assert (result.block, result.energy) == (block + 1, 3)
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(block)
                   for token in mechanic_tokens(card))
