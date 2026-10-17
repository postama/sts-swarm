"""Event-visible random relic payment uses a reproducible eligible draw."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.relics import (ANCHOR, FUSION_HAMMER,
                                                      RED_MASK)


PAY = Effect(EffectType.PAY_REVEALED_RELIC, 1, Target.SELF)
EVENT = EventDefinition("random payment", (
    EventOptionDefinition("trade", (PAY,), min_payable_relics=1),
    EventOptionDefinition("leave"),
), reveal_payable_relic=True)


def _start(relics, seed=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics, event_seed=seed),
        RoomKind.EVENT), EVENT)


def test_reveal_chooses_only_payable_relic_and_pays_that_relic():
    state = _start((FUSION_HAMMER, ANCHOR))
    assert state.event_revealed_relic_index == 1
    assert available_event_options(state) == ("trade", "leave")
    paid = choose_event_option(state, "trade")
    assert paid.relics == (FUSION_HAMMER,)
    assert paid.event_revealed_relic_index is None


def test_reveal_is_deterministic_and_absent_without_eligible_relics():
    first = _start((ANCHOR, RED_MASK), seed=11)
    second = _start((ANCHOR, RED_MASK), seed=11)
    assert first.event_revealed_relic_index == second.event_revealed_relic_index
    assert first.event_rng_state == second.event_rng_state
    no_payment = _start((FUSION_HAMMER,))
    assert no_payment.event_revealed_relic_index is None
    assert available_event_options(no_payment) == ("leave",)
    with pytest.raises(ValueError, match="payable relic"):
        choose_event_option(no_payment, "trade")


def test_reveal_and_payment_encode_owned_relic_semantics():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 206 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert any(token.effect_type == EffectType.PAY_REVEALED_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    renamed = EventDefinition("renamed", EVENT.options, reveal_payable_relic=True)
    assert mechanic_tokens(renamed) == tokens
    with pytest.raises(ValueError, match="revealed relic payment"):
        Effect(EffectType.PAY_REVEALED_RELIC, 0, Target.SELF)
    with pytest.raises(ValueError, match="valid options"):
        EventDefinition("unrevealed", (EventOptionDefinition("trade", (PAY,)),))
