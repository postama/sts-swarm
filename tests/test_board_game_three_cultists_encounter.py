"""Three Cultists share gameplay while retaining distinct combat members."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EndTurn, RoomKind, begin_combat, enter_room,
                           finish_combat, new_run, step)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THREE_CULTISTS
from spire_rl.game.content.board_game.enemies import CULTIST


def test_three_cultists_each_attack_and_yield_group_reward():
    assert ENCOUNTERS[THREE_CULTISTS.key] is THREE_CULTISTS
    assert THREE_CULTISTS.enemies == (CULTIST,) * 3
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, THREE_CULTISTS)
    assert len(combat.enemy_members) == 3
    attacked = step(combat, EndTurn())
    assert attacked.player_hp == 27
    assert all(member.strength == 1 for member in attacked.enemy_members)
    attacked.enemy_hp = 0
    attacked.enemy_members[1].hp = 0
    attacked.enemy_members[2].hp = 0
    finished = finish_combat(run, attacked)
    assert finished.pending_gold_rewards == (2,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(THREE_CULTISTS)) == 3
