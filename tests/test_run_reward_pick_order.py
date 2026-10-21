"""Board-game reward types can be claimed in any order (rulebook v2.30 p8)."""

from spire_rl.game import (EncounterRewardDefinition, EnemyDefinition, RoomKind,
                           begin_combat, claim_gold_reward, claim_potion_reward,
                           claim_relic_reward, enter_room, finish_combat,
                           new_run, skip_upgrade_reward)
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.relics import ANCHOR


def test_relic_can_be_claimed_before_independent_gold_potion_and_upgrade_rewards():
    state = enter_room(new_run((), {}, player_hp=5,
                               relic_deck=(ANCHOR.key,),
                               relic_catalog={ANCHOR.key: ANCHOR},
                               potion_deck=(BLOCK_POTION.key,)),
                       RoomKind.ELITE)
    combat = begin_combat(state, EnemyDefinition("reward foe", 1, 0))
    combat.enemy_hp = 0
    offered = finish_combat(
        state, combat, encounter_reward=EncounterRewardDefinition(
            "reward foe", gold=2, potion=True, relic=True, upgrade=True))
    assert offered.pending_gold_rewards == (2,)
    assert len(offered.pending_potion_rewards) == 1
    assert offered.pending_upgrade_rewards == 1
    claimed = claim_relic_reward(offered, 0)
    assert claimed.relics == (ANCHOR,)
    assert claimed.pending_gold_rewards == (2,)
    assert len(claimed.pending_potion_rewards) == 1
    assert claimed.pending_upgrade_rewards == 1
    claimed = claim_potion_reward(claimed, 0)
    claimed = claim_gold_reward(claimed)
    claimed = skip_upgrade_reward(claimed)
    assert claimed.gold == 2
    assert claimed.potions == (BLOCK_POTION,)
    assert claimed.pending_gold_rewards == ()
    assert claimed.pending_potion_rewards == ()
    assert claimed.pending_upgrade_rewards == 0
