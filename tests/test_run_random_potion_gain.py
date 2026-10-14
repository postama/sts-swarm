"""Out-of-combat random potion draws share deck and pending-claim behavior."""

import pytest

from spire_rl.game import (Effect, EffectType, EnemyDefinition, PotionDefinition,
                           Target, begin_combat, claim_run_pending_potion,
                           discard_run_potion, new_run, use_run_potion)
from spire_rl.game.content.board_game.potions import BLOCK_POTION, ENERGY_POTION
from spire_rl.game.content.board_game.relics import SOZU

DRAW = PotionDefinition("test-run-draw", (
    Effect(EffectType.GAIN_RANDOM_POTIONS, 2, Target.SELF),
))
CATALOG = {p.key: p for p in (BLOCK_POTION, ENERGY_POTION)}
DECK = (BLOCK_POTION.key, ENERGY_POTION.key)


def test_run_draw_with_open_slot_fills_inventory_and_carries_deck_to_combat() -> None:
    state = new_run((), {}, player_hp=10, potions=(DRAW,), potion_capacity=2,
                    potion_deck=DECK, potion_catalog=CATALOG)
    used = use_run_potion(state, 0)
    assert used.potions == (BLOCK_POTION, ENERGY_POTION)
    assert used.pending_potions == ()
    assert used.potion_deck == DECK
    assert begin_combat(used, EnemyDefinition("dummy", 10, 0)).potions == [
        BLOCK_POTION, ENERGY_POTION]
    assert state.potions == (DRAW,)


def test_full_run_inventory_requires_potion_slot_for_each_pending_draw() -> None:
    state = new_run((), {}, player_hp=10, potions=(DRAW, BLOCK_POTION),
                    potion_capacity=2, potion_deck=DECK, potion_catalog=CATALOG)
    used = use_run_potion(state, 0)
    assert used.potions == (BLOCK_POTION,)
    assert used.pending_potions == (BLOCK_POTION, ENERGY_POTION)
    with pytest.raises(ValueError, match="pending potions"):
        begin_combat(used, EnemyDefinition("dummy", 10, 0))
    claimed = claim_run_pending_potion(used, 1)
    with pytest.raises(ValueError, match="open a potion slot"):
        claim_run_pending_potion(claimed, 0)
    opened = discard_run_potion(claimed, 0)
    finished = claim_run_pending_potion(opened, 0)
    assert finished.potions == (ENERGY_POTION, BLOCK_POTION)
    assert finished.pending_potions == ()


def test_sozu_prevents_run_draw_without_advancing_deck() -> None:
    state = new_run((), {}, player_hp=10, relics=(SOZU,), potions=(DRAW,),
                    potion_deck=DECK, potion_catalog=CATALOG)
    used = use_run_potion(state, 0)
    assert used.potions == ()
    assert used.pending_potions == ()
    assert used.potion_deck == DECK
