"""The Lab's potion rewards follow its source die and Brew branches."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.events import EVENTS, LAB
from spire_rl.game.content.board_game.potions import (BLOCK_POTION, FIRE_POTION,
                                                       GAMBLERS_BREW)
from spire_rl.game.content.board_game.relics import (GAMBLING_CHIP, THE_ABACUS,
                                                      TOOLBOX)


def _search(seed, *, relics=(), potions=()):
    started = start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed, relics=relics,
        potions=potions, potion_deck=(BLOCK_POTION.key, FIRE_POTION.key)),
        RoomKind.EVENT), LAB)
    assert available_event_options(started) == ("search",)
    return choose_event_option(started, "search")


@pytest.mark.parametrize("seed,relics,rolls", (
    (0, (), (6,)),
    (4, (THE_ABACUS,), (3,)),
    (3, (TOOLBOX,), (1,)),
    (3, (GAMBLING_CHIP,), (1, 5)),
))
def test_winning_roll_grants_two_potion_rewards(seed, relics, rolls):
    state = _search(seed, relics=relics, potions=(GAMBLERS_BREW,))
    assert state.event_die_rolls == rolls and state.event_die_success
    assert state.pending_potion_rewards == (BLOCK_POTION, FIRE_POTION)
    assert available_event_options(state) == ("claim",)
    assert choose_event_option(state, "claim").event_resolved


def test_failed_roll_grants_one_or_brew_can_buy_second():
    failed = _search(11)
    assert failed.event_die_rolls == (2,) and not failed.event_die_success
    assert failed.pending_potion_rewards == (BLOCK_POTION,)
    assert available_event_options(failed) == ("claim",)
    assert choose_event_option(failed, "claim").pending_potion_rewards == (BLOCK_POTION,)

    with_brew = _search(11, potions=(GAMBLERS_BREW,))
    assert available_event_options(with_brew) == ("claim", "use_gamblers_brew")
    saved = choose_event_option(with_brew, "claim")
    assert saved.potions == (GAMBLERS_BREW,)
    spent = choose_event_option(with_brew, "use_gamblers_brew")
    assert spent.potions == () and spent.event_resolved
    assert spent.pending_potion_rewards == (BLOCK_POTION, FIRE_POTION)


def test_catalog_and_encoder_expose_conditional_reward():
    assert EVENTS[LAB.key] is LAB
    tokens = mechanic_tokens(LAB)
    assert any(token.effect_type == EffectType.ROLL_EVENT_DIE
               and token.resource == Resource.DIE_ROLL for token in tokens)
    assert sum(token.effect_type == EffectType.GAIN_RANDOM_POTIONS
               for token in tokens) == 3
    assert any(token.kind == 214 for token in tokens)
    assert any(token.kind == 217 for token in tokens)
    assert any(token.kind == 218 for token in tokens)
