"""A chosen relic can be surrendered before an event draws its reward."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, claim_event_relic,
                           choose_event_option, enter_room, new_run,
                           start_event)
from spire_rl.game.content.board_game.relics import (ANCHOR, FUSION_HAMMER,
                                                      OLD_COIN)


EVENT = EventDefinition("trade", (
    EventOptionDefinition("exchange", (
        Effect(EffectType.PAY_CHOSEN_RELIC, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("leave"),
))


def _start(relics):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics,
        relic_deck=(OLD_COIN.key,),
        relic_catalog={OLD_COIN.key: OLD_COIN}),
        RoomKind.EVENT), EVENT)


def test_chosen_payment_precedes_reward_and_rejects_ineligible_relic():
    state = _start((FUSION_HAMMER, ANCHOR))
    with pytest.raises(ValueError, match="relic payment choice"):
        choose_event_option(state, "exchange")
    with pytest.raises(ValueError, match="cannot be used as payment"):
        choose_event_option(state, "exchange", pay_relic_index=0)
    pending = choose_event_option(state, "exchange", pay_relic_index=1)
    assert pending.relics == (FUSION_HAMMER,)
    assert pending.pending_event_relic_key == OLD_COIN.key
    claimed = claim_event_relic(pending)
    assert claimed.relics == (FUSION_HAMMER, OLD_COIN)
    assert claimed.gold == 10


def test_option_guard_and_encoder_expose_payment_before_reward():
    assert available_event_options(_start((FUSION_HAMMER,))) == ("leave",)
    tokens = mechanic_tokens(EVENT)
    payment = next(index for index, token in enumerate(tokens)
                   if token.effect_type == EffectType.PAY_CHOSEN_RELIC)
    reward = next(index for index, token in enumerate(tokens)
                  if token.effect_type == EffectType.GAIN_RANDOM_RELIC)
    assert payment < reward
    assert tokens[payment].resource == Resource.OWNED_RELICS
    with pytest.raises(ValueError, match="chosen relic payment"):
        Effect(EffectType.PAY_CHOSEN_RELIC, 0, Target.SELF)
