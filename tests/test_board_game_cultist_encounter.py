"""The direct Cultist registration carries Ritual and one gold reward."""

from spire_rl.game import EndTurn, RoomKind, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import CULTIST, ENCOUNTERS


def test_solo_cultist_ritual_and_reward():
    assert ENCOUNTERS[CULTIST.key] is CULTIST
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, CULTIST)
    assert (combat.enemy_definition.key, combat.enemy_hp, combat.enemy_ritual) == (
        "BGCultist", 9, 1)
    combat = step(combat, EndTurn())
    assert combat.enemy_strength == 1
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
