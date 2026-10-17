"""Relic trades choose payment after the reward is equipped.

Source: events/BGFaceTrader.java.
"""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target,
                           claim_event_relic, choose_event_option, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.relics import ANCHOR, OLD_COIN, RED_MASK


TRADE = EventDefinition("relic trade probe", (EventOptionDefinition("trade", (
    Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    Effect(EffectType.PAY_RELIC, 1, Target.SELF),
)),))


def _revealed(reward, *, relics=()):
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics,
        relic_deck=(reward.key,), relic_catalog={reward.key: reward}),
        RoomKind.EVENT), TRADE)
    return choose_event_option(state, "trade")


def test_payment_choice_uses_post_equip_relic_indices():
    revealed = _revealed(OLD_COIN, relics=(RED_MASK,))
    assert revealed.relics == (RED_MASK,)
    with pytest.raises(ValueError, match="requires a relic choice"):
        claim_event_relic(revealed)
    paid = claim_event_relic(revealed, pay_relic_index=0)
    assert paid.relics == (OLD_COIN,)
    assert paid.gold == 10
    assert paid.pending_event_relic_key is None


def test_newly_equipped_relic_can_itself_be_paid():
    paid = claim_event_relic(_revealed(ANCHOR), pay_relic_index=0)
    assert paid.relics == ()
    with pytest.raises(ValueError, match="cannot be used"):
        claim_event_relic(_revealed(OLD_COIN, relics=(RED_MASK,)),
                          pay_relic_index=1)


def test_no_payable_relic_allows_source_softlock_escape():
    claimed = claim_event_relic(_revealed(OLD_COIN))
    assert claimed.relics == (OLD_COIN,)
    with pytest.raises(ValueError, match="no relic can be used"):
        claim_event_relic(_revealed(OLD_COIN), pay_relic_index=0)


def test_unmapped_payment_eligibility_is_not_treated_as_unpayable():
    unmapped = RelicDefinition("unmapped payment", ())
    with pytest.raises(NotImplementedError, match="eligibility is unmapped"):
        claim_event_relic(_revealed(OLD_COIN, relics=(unmapped,)))


def test_relic_payment_is_encoded_as_owned_relic_loss():
    tokens = mechanic_tokens(TRADE)
    assert any(token.effect_type == EffectType.PAY_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    with pytest.raises(ValueError, match="one self relic"):
        Effect(EffectType.PAY_RELIC, 2, Target.SELF)
