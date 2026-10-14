"""Run potion inventory has a limit and supports skip, replacement, and prevention."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (RelicDefinition, Resource, Trigger, new_run,
                           obtain_potion)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION, ENERGY_POTION,
                                                       FIRE_POTION, WEAK_POTION)


def test_potion_gain_fills_inventory_then_can_skip_or_replace():
    state = new_run((), {}, player_hp=10)
    first = obtain_potion(state, BLOCK_POTION)
    second = obtain_potion(first, ENERGY_POTION)
    full = obtain_potion(second, FIRE_POTION)
    assert (state.potion_capacity, full.potions) == (
        3, (BLOCK_POTION, ENERGY_POTION, FIRE_POTION))
    assert obtain_potion(full, WEAK_POTION) is full
    replaced = obtain_potion(full, WEAK_POTION, replace_index=1)
    assert replaced.potions == (BLOCK_POTION, WEAK_POTION, FIRE_POTION)
    assert full.potions == (BLOCK_POTION, ENERGY_POTION, FIRE_POTION)
    with pytest.raises(ValueError, match="full"):
        obtain_potion(first, FIRE_POTION, replace_index=0)
    with pytest.raises(IndexError):
        obtain_potion(full, WEAK_POTION, replace_index=3)


def test_potion_capacity_is_configurable_for_ascension():
    state = new_run((), {}, player_hp=10, potion_capacity=2,
                    potions=(BLOCK_POTION, ENERGY_POTION))
    assert obtain_potion(state, FIRE_POTION) is state
    with pytest.raises(ValueError, match="invalid run"):
        new_run((), {}, player_hp=10, potion_capacity=2,
                potions=(BLOCK_POTION, ENERGY_POTION, FIRE_POTION))


def test_owned_relic_can_prevent_potion_gain_and_is_encoded():
    blocker = RelicDefinition("potion-blocker", (),
                              prevents_potion_obtain=True)
    state = new_run((), {}, player_hp=10, relics=(blocker,))
    assert obtain_potion(state, BLOCK_POTION) is state
    assert state.potions == ()
    tokens = mechanic_tokens(blocker)
    assert any(token.kind == 159
               and token.trigger == Trigger.POTION_OBTAIN_ATTEMPT
               and token.resource == Resource.OWNED_POTIONS for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(blocker).shape == (16,)
