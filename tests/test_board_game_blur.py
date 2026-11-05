import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import BLUR, CARDS, PREPARED


@pytest.mark.parametrize("key,base_block", (("BGBlur", 2), ("BGBlur+", 3)))
def test_blur_gains_extra_block_after_discard_this_turn(key, base_block):
    plain = new_game(deck=(), cards=CARDS, enemy_attack=0)
    plain.hand = [key]
    assert step(plain, PlayCard(0)).block == base_block

    ready = new_game(deck=(), cards=CARDS, enemy_attack=0)
    ready.hand = [PREPARED.key, "BGStrike_G", key]
    ready.player_dexterity = 1
    pending = step(ready, PlayCard(0))
    discarded = step(pending, DiscardCard(0))
    after = step(discarded, PlayCard(0))
    assert after.block == base_block + 3


def test_blur_is_registered_and_encodes_discard_bonus():
    assert CARDS[BLUR.key] is BLUR
    assert CARDS[BLUR.upgrade.key] is BLUR.upgrade
    for card in (BLUR, BLUR.upgrade):
        tokens = mechanic_tokens(card)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.GAIN_BLOCK, EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN]
        assert any(token.effect_type == EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN and
                   token.resource == Resource.CARDS_DISCARDED_THIS_TURN for token in tokens)


def test_blur_checks_discard_count_when_played_and_encodes_both_block_amounts():
    for card, base in ((BLUR, 2), (BLUR.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS)
        state.hand = [card.key]
        state.cards_discarded_this_turn = 1
        result = step(state, PlayCard(0))
        assert result.block == base + 1

        effects = [token for token in mechanic_tokens(card) if token.effect_type]
        assert [token.amount for token in effects] == [log1p(base), log1p(1)]
        assert [token.effect_type for token in effects] == [
            EffectType.GAIN_BLOCK, EffectType.GAIN_BLOCK_IF_DISCARDED_THIS_TURN]
