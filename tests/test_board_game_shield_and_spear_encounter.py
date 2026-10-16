"""The pinned Shield and Spear group is playable from run combat."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseCardOption, EffectType, RoomKind,
                           begin_combat, enter_room, finish_combat,
                           legal_actions, new_run, step)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SHIELD_AND_SPEAR
from spire_rl.game.content.board_game.enemies import SPIRE_SHIELD, SPIRE_SPEAR


def test_shield_and_spear_group_positions_choices_and_reward():
    assert ENCOUNTERS[SHIELD_AND_SPEAR.key] is SHIELD_AND_SPEAR
    assert SHIELD_AND_SPEAR.enemies == (SPIRE_SPEAR, SPIRE_SHIELD)
    assert SHIELD_AND_SPEAR.rows == (0, 1)
    run = enter_room(new_run((), {}, player_hp=40,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, SHIELD_AND_SPEAR)
    assert [member.row for member in combat.enemy_members] == [0, 1]
    assert legal_actions(combat) == (ChooseCardOption(0), ChooseCardOption(1))
    faced = step(combat, ChooseCardOption(0))
    assert faced.pending_card_options == ()
    faced.enemy_hp = 0
    faced.enemy_members[1].hp = 0
    finished = finish_combat(run, faced)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in mechanic_tokens(SHIELD_AND_SPEAR))
