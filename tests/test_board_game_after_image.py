from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, EffectType, PlayCard, Resource,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import AFTER_IMAGE, CARDS, PREPARED
from spire_rl.game.content.board_game.powers import AFTER_IMAGE as AFTER_IMAGE_POWER


@pytest.mark.parametrize("key,cost", (("BGAfterImage", 1), ("BGAfterImage+", 0)))
def test_after_image_card_grants_block_on_subsequent_discard(key, cost):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key, PREPARED.key, "BGStrike_G"]
    powered = step(state, PlayCard(0))
    assert (powered.energy, powered.power_stacks[AFTER_IMAGE_POWER.key]) == (
        state.energy - cost, 1)
    assert powered.block == 0
    pending = step(powered, PlayCard(0))
    after = step(pending, DiscardCard(0))
    assert (after.block, after.active_powers) == (1, [key])


def test_after_image_card_is_registered_and_encodes_power_trigger():
    assert CARDS[AFTER_IMAGE.key] is AFTER_IMAGE
    assert CARDS[AFTER_IMAGE.upgrade.key] is AFTER_IMAGE.upgrade
    for card, cost in ((AFTER_IMAGE, 1), (AFTER_IMAGE.upgrade, 0)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == log1p(1) for token in tokens)
        assert any(token.trigger == Trigger.DISCARD_ACTION for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.resource == Resource.PLAYER_BLOCK for token in tokens)
        assert any(token.kind == 3 and token.resource == Resource.ENERGY
                   and token.amount == log1p(cost) for token in tokens)
