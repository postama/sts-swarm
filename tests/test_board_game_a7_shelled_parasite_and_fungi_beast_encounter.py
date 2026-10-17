"""The A7 pair uses the summoned Fungi Beast and its death reaction."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, RoomKind, Target, begin_combat,
                           enter_room, finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import (A7_SHELLED_PARASITE_AND_FUNGI_BEAST,
                                                        ENCOUNTERS)
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.engine import _resolve, _target_enemy


def test_a7_parasite_and_summoned_fungi_beast_source_behavior_and_reward():
    encounter = A7_SHELLED_PARASITE_AND_FUNGI_BEAST
    assert ENCOUNTERS[encounter.key] is encounter
    run = enter_room(new_run((), {}, player_hp=25,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert [member.hp for member in combat.enemy_members] == [16, 6]
    assert combat.enemy_members[1].definition.key == "BGFungiBeast_s2!"
    with _target_enemy(combat, 1):
        _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY))
    assert combat.player_vulnerable == 1
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(encounter)) == 2
