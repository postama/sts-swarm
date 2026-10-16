"""The registered Donu and Deca pair keeps source order and reward alias."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EndTurn, RoomKind, begin_combat, enter_room,
                           finish_combat, new_run, step)
from spire_rl.game.content.board_game.encounters import DONU_AND_DECA, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.donu_and_deca import make_donu_and_deca


def test_donu_and_deca_group_attacks_and_uses_source_reward_alias():
    assert ENCOUNTERS[DONU_AND_DECA.key] is DONU_AND_DECA
    assert [enemy.key for enemy in DONU_AND_DECA.enemies] == ["BGDeca", "BGDonu"]
    assert DONU_AND_DECA.reward.key == "Donu and Deca"
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, DONU_AND_DECA)
    assert [member.row for member in combat.enemy_members] == [0, 0]
    after = step(combat, EndTurn())
    assert after.player_hp == 24  # Deca's two 3-damage hits
    assert after.enemy_strength == 1  # Donu strengthens both members
    after.enemy_hp = 0
    after.enemy_members[1].hp = 0
    finished = finish_combat(run, after)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_relic_rewards == ()


def test_donu_and_deca_ascension_variant_and_group_encoding():
    harder = make_donu_and_deca(10)
    assert [enemy.hp for enemy in harder.enemies] == [55, 55]
    tokens = mechanic_tokens(harder)
    assert sum(token.entity_type == 3 for token in tokens) == 2
    assert mechanic_tokens(DONU_AND_DECA) != tokens
