"""Won combat returns persistent inventory and resources to its run."""

import pytest

from spire_rl.game import (EnemyDefinition, UsePotion, begin_combat,
                           finish_combat, new_run, step)
from spire_rl.game.content.board_game.potions import (BLOCK_POTION,
                                                      ENERGY_POTION,
                                                      ENTROPIC_BREW,
                                                      FIRE_POTION)


def test_finish_combat_carries_used_and_drawn_potions_and_source_deck() -> None:
    deck = (BLOCK_POTION.key, ENERGY_POTION.key)
    run = new_run((), {}, player_hp=10, gold=3,
                  potions=(ENTROPIC_BREW, FIRE_POTION), potion_deck=deck)
    combat = begin_combat(run, EnemyDefinition("dummy", 4, 0))
    combat = step(combat, UsePotion(0))
    assert combat.potions == [FIRE_POTION, BLOCK_POTION, ENERGY_POTION]
    combat = step(combat, UsePotion(0))
    assert combat.winner == "player"
    combat.player_hp = 8
    combat.player_gold = 5
    finished = finish_combat(run, combat)
    assert (finished.player_hp, finished.gold) == (8, 5)
    assert finished.potions == (BLOCK_POTION, ENERGY_POTION)
    assert finished.potion_deck == deck
    assert run.potions == (ENTROPIC_BREW, FIRE_POTION)
    assert run.player_hp == 10


def test_finish_combat_rejects_unwon_or_unresolved_state() -> None:
    run = new_run((), {}, player_hp=10)
    combat = begin_combat(run, EnemyDefinition("dummy", 4, 0))
    with pytest.raises(ValueError, match="won combat"):
        finish_combat(run, combat)
    combat.enemy_hp = 0
    combat.pending_potions.append(BLOCK_POTION)
    with pytest.raises(ValueError, match="pending combat potions"):
        finish_combat(run, combat)
