import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, PROTECT


def test_protect_is_retained_and_grants_three_block_when_played():
    state = new_game(deck=(PROTECT.key,), cards=CARDS, hand_size=1)
    after_turn = step(state, EndTurn())
    assert after_turn.hand == [PROTECT.key]
    result = step(after_turn, PlayCard(0))
    assert (result.block, result.energy) == (3, 1)


def test_source_protect_upgrade_retains_and_encodes_any_player_block():
    for card, block in ((PROTECT, 3), (PROTECT.upgrade, 4)):
        state = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        state.player_dexterity = 1
        retained = step(state, EndTurn())
        assert retained.hand == [card.key]
        result = step(retained, PlayCard(0))
        assert result.block == block + 1
        tokens = mechanic_tokens(card)
        assert any(token.kind == 8 for token in tokens)
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(block)
                   for token in tokens)
