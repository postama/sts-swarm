"""Entropic Brew draws two potions in combat and outside combat."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ClaimPendingPotion, EffectType, EndTurn, Resource,
                           UsePotion, legal_actions, new_game, new_run,
                           step, use_run_potion)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION, ENERGY_POTION,
                                                      ENTROPIC_BREW, POTIONS)
from spire_rl.game.content.board_game.relics import SOZU

DECK = (BLOCK_POTION.key, ENERGY_POTION.key)


def test_entropic_brew_definition_and_combat_draw() -> None:
    assert POTIONS[ENTROPIC_BREW.key] is ENTROPIC_BREW
    assert ENTROPIC_BREW.effects[0].type == EffectType.GAIN_RANDOM_POTIONS
    state = new_game(deck=(), enemy_attack=0, potions=(ENTROPIC_BREW,),
                     potion_deck=DECK)
    used = step(state, UsePotion(0))
    assert used.potions == [BLOCK_POTION, ENERGY_POTION]
    assert used.pending_potions == []


def test_entropic_brew_full_inventory_offers_two_pending_choices() -> None:
    state = new_game(deck=(), enemy_attack=0,
                     potions=(ENTROPIC_BREW, BLOCK_POTION),
                     potion_capacity=2, potion_deck=DECK)
    used = step(state, UsePotion(0))
    assert used.potions == [BLOCK_POTION]
    assert used.pending_potions == [BLOCK_POTION, ENERGY_POTION]
    assert EndTurn() not in legal_actions(used)
    selected = step(used, ClaimPendingPotion(1))
    assert selected.potions == [BLOCK_POTION, ENERGY_POTION]
    assert selected.pending_potions == [BLOCK_POTION]


def test_entropic_brew_one_open_slot_gains_both_after_consumption() -> None:
    state = new_game(deck=(), enemy_attack=0, potions=(ENTROPIC_BREW,),
                     potion_capacity=2, potion_deck=DECK)
    used = step(state, UsePotion(0))
    assert used.potions == [BLOCK_POTION, ENERGY_POTION]
    assert used.pending_potions == []
    assert any(token.effect_type == EffectType.GAIN_RANDOM_POTIONS
               and token.resource == Resource.OWNED_POTIONS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(ENTROPIC_BREW))


def test_entropic_brew_works_outside_combat_and_sozu_blocks_gains() -> None:
    state = new_run((), {}, player_hp=10, potions=(ENTROPIC_BREW,),
                    potion_deck=DECK)
    used = use_run_potion(state, 0)
    assert used.potions == (BLOCK_POTION, ENERGY_POTION)
    assert used.pending_potions == ()
    blocked = use_run_potion(new_run((), {}, player_hp=10, relics=(SOZU,),
                                     potions=(ENTROPIC_BREW,), potion_deck=DECK), 0)
    assert blocked.potions == ()
    assert blocked.potion_deck == DECK
