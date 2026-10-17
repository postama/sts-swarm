"""Transient's encounter is won when Fading expires after four turns."""

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, TRANSIENT


def test_transient_encounter_fades_and_rewards_two_gold():
    assert ENCOUNTERS[TRANSIENT.key] is TRANSIENT
    run = enter_room(new_run((), {}, player_hp=100), RoomKind.COMBAT)
    combat = begin_combat(run, TRANSIENT)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGTransient", 99)
    for _ in range(4):
        combat = step(combat, EndTurn())
    assert combat.winner == "player"
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
