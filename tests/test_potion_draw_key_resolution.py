"""Potion deck lookup labels resolve to runtime potion IDs."""

from spire_rl.game import new_run, use_run_potion
from spire_rl.game.content.board_game.potions import ENTROPIC_BREW, WEAK_POTION
from spire_rl.game.potion_deck import potion_from_draw_key


def test_weak_potion_draw_label_resolves_to_source_runtime_id():
    assert potion_from_draw_key({WEAK_POTION.key: WEAK_POTION},
                                "BGWeak Potion") is WEAK_POTION
    run = new_run((), {}, player_hp=10, potions=(ENTROPIC_BREW,),
                  potion_deck=("BGWeak Potion", "BGBlock Potion"))
    gained = use_run_potion(run, 0)
    assert gained.potions[0] is WEAK_POTION


def test_every_physical_draw_label_has_a_playable_potion():
    from spire_rl.game.content.board_game.potions import POTIONS
    from spire_rl.game.potion_deck import BOARD_GAME_POTION_DECK

    assert all(potion_from_draw_key(POTIONS, key).key in POTIONS
               for key in BOARD_GAME_POTION_DECK)
