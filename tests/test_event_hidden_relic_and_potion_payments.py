"""Event payments distinguish hidden random relics from chosen potions."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.potions import BLOCK_POTION, ENERGY_POTION
from spire_rl.game.content.board_game.relics import (ANCHOR, FUSION_HAMMER,
                                                      RED_MASK)


EVENT = EventDefinition("trade", (
    EventOptionDefinition("relic", (
        Effect(EffectType.PAY_RANDOM_RELIC, 1, Target.SELF),
    ), min_payable_relics=1),
    EventOptionDefinition("potion", (
        Effect(EffectType.PAY_POTION, 1, Target.SELF),
    ), min_potions=1),
    EventOptionDefinition("leave"),
), select_hidden_payable_relic=True)


def _start(*, relics=(), potions=(), seed=0):
    return start_event(enter_room(new_run(
        (), {}, player_hp=10, relics=relics, potions=potions,
        event_seed=seed), RoomKind.EVENT), EVENT)


def test_hidden_relic_payment_is_seeded_and_respects_eligibility():
    first = _start(relics=(FUSION_HAMMER, ANCHOR, RED_MASK), seed=17)
    second = _start(relics=(FUSION_HAMMER, ANCHOR, RED_MASK), seed=17)
    assert first.event_revealed_relic_index is None
    assert first.event_hidden_relic_index == second.event_hidden_relic_index
    assert first.event_rng_state != 17
    assert choose_event_option(first, "leave").event_rng_state == first.event_rng_state
    paid = choose_event_option(first, "relic")
    assert paid.relics == choose_event_option(second, "relic").relics
    assert len(paid.relics) == 2
    assert FUSION_HAMMER in paid.relics
    assert paid.event_rng_state == first.event_rng_state
    assert paid.event_hidden_relic_index is None
    with pytest.raises(ValueError, match="does not exchange a relic"):
        choose_event_option(first, "relic", pay_relic_index=1)


def test_potion_payment_uses_chosen_slot_and_availability():
    state = _start(potions=(BLOCK_POTION, ENERGY_POTION))
    assert available_event_options(state) == ("potion", "leave")
    with pytest.raises(ValueError, match="potion payment choice"):
        choose_event_option(state, "potion")
    paid = choose_event_option(state, "potion", pay_potion_index=1)
    assert paid.potions == (BLOCK_POTION,)
    assert state.potions == (BLOCK_POTION, ENERGY_POTION)
    with pytest.raises(IndexError, match="potion payment index"):
        choose_event_option(state, "potion", pay_potion_index=2)
    with pytest.raises(ValueError, match="does not exchange a potion"):
        choose_event_option(state, "leave", pay_potion_index=0)


def test_payment_effects_encode_source_resources_and_require_one_self_target():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.PAY_RANDOM_RELIC
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.effect_type == EffectType.PAY_POTION
               and token.resource == Resource.OWNED_POTIONS for token in tokens)
    assert any(token.kind == 207 and token.resource == Resource.OWNED_POTIONS
               for token in tokens)
    assert any(token.kind == 208 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    with pytest.raises(ValueError, match="random relic payment"):
        Effect(EffectType.PAY_RANDOM_RELIC, 0, Target.SELF)
    with pytest.raises(ValueError, match="potion payment"):
        Effect(EffectType.PAY_POTION, 1, Target.ENEMY)
    with pytest.raises(ValueError, match="valid options"):
        EventDefinition("unselected", (EventOptionDefinition("pay", (
            Effect(EffectType.PAY_RANDOM_RELIC, 1, Target.SELF),
        )),))
