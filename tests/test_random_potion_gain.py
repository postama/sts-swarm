"""Shared combat behavior for drawing physical potions and resolving inventory space."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ClaimPendingPotion, DiscardPotion, Effect, EffectType,
                           EndTurn, IllegalAction, PotionDefinition, Resource,
                           Target, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION, ENERGY_POTION,
                                                      FIRE_POTION)
from spire_rl.game.content.board_game.relics import SOZU

DRAW = PotionDefinition("test-draw-potions", (
    Effect(EffectType.GAIN_RANDOM_POTIONS, 2, Target.SELF),
))
CATALOG = {p.key: p for p in (BLOCK_POTION, ENERGY_POTION, FIRE_POTION)}
DECK = (BLOCK_POTION.key, ENERGY_POTION.key, FIRE_POTION.key)


def test_potion_draw_fills_open_slots_and_cycles_deck() -> None:
    state = new_game(deck=(), enemy_attack=0, potions=(DRAW,),
                     potion_deck=DECK, potion_catalog=CATALOG)
    used = step(state, UsePotion(0))
    assert used.potions == [BLOCK_POTION, ENERGY_POTION]
    assert used.pending_potions == []
    assert used.potion_deck == (FIRE_POTION.key, BLOCK_POTION.key, ENERGY_POTION.key)
    assert state.potions == [DRAW]
    assert state.potion_deck == DECK


def test_full_inventory_draw_is_pending_until_slots_are_opened() -> None:
    state = new_game(deck=(), enemy_attack=0, potions=(DRAW, FIRE_POTION),
                     potion_capacity=2, potion_deck=DECK, potion_catalog=CATALOG)
    used = step(state, UsePotion(0))
    assert used.potions == [FIRE_POTION]
    assert used.pending_potions == [BLOCK_POTION, ENERGY_POTION]
    assert ClaimPendingPotion(1) in legal_actions(used)
    assert EndTurn() not in legal_actions(used)
    claimed = step(used, ClaimPendingPotion(1))
    assert claimed.potions == [FIRE_POTION, ENERGY_POTION]
    with pytest.raises(IllegalAction):
        step(claimed, ClaimPendingPotion(0))
    opened = step(claimed, DiscardPotion(0))
    finished = step(opened, ClaimPendingPotion(0))
    assert finished.potions == [ENERGY_POTION, BLOCK_POTION]
    assert finished.pending_potions == []
    assert EndTurn() in legal_actions(finished)


def test_sozu_blocks_potion_draw_without_advancing_source_deck() -> None:
    state = new_game(deck=(), enemy_attack=0, relics=(SOZU,), potions=(DRAW,),
                     potion_deck=DECK, potion_catalog=CATALOG)
    used = step(state, UsePotion(0))
    assert used.potions == []
    assert used.pending_potions == []
    assert used.potion_deck == DECK


def test_random_potion_gain_has_shared_semantic_resource() -> None:
    assert any(token.effect_type == EffectType.GAIN_RANDOM_POTIONS
               and token.resource == Resource.OWNED_POTIONS
               and token.amount == math.log1p(2) for token in mechanic_tokens(DRAW))
    with pytest.raises(ValueError, match="random potion gain"):
        Effect(EffectType.GAIN_RANDOM_POTIONS, 0, Target.SELF)
    with pytest.raises(ValueError, match="random potion gain"):
        Effect(EffectType.GAIN_RANDOM_POTIONS, 2, Target.ENEMY)
