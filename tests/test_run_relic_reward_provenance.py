"""Relic reward closeout distinguishes relic triggers from event and combat sources."""

from spire_rl.game import (ActKey, Effect, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, EventDefinition, EventOptionDefinition,
                           RoomKind, Target, begin_combat, claim_relic_reward,
                           choose_event_option, enter_room, finish_combat,
                           new_run, skip_relic_reward, start_event)
from spire_rl.game.content.board_game.relics import ANCHOR


def _run():
    return new_run((), {}, player_hp=10, relic_deck=(ANCHOR.key,),
                   relic_catalog={ANCHOR.key: ANCHOR},
                   act_keys=frozenset({ActKey.SAPPHIRE}))


def test_encounter_relic_can_be_claimed_or_skipped_without_relic_source():
    run = enter_room(_run(), RoomKind.ELITE)
    combat = begin_combat(run, EnemyDefinition("probe", 1, 0))
    combat.enemy_hp = 0
    reward = EncounterRewardDefinition("elite probe", relic=True)
    offered = finish_combat(run, combat, encounter_reward=reward)
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    claimed = claim_relic_reward(offered, 0)
    assert claimed.relics == (ANCHOR,)
    assert claimed.pending_relic_reward_source is None
    skipped = skip_relic_reward(offered, 0)
    assert skipped.relics == ()
    assert skipped.pending_relic_reward_source is None


def test_event_relic_reward_closes_without_looking_up_event_as_relic():
    event = EventDefinition("reward probe", (EventOptionDefinition(
        "take", (Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS,
                        1, Target.SELF),)),))
    started = start_event(enter_room(_run(), RoomKind.EVENT), event)
    offered = choose_event_option(started, "take")
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    claimed = claim_relic_reward(offered, 0)
    assert claimed.relics == (ANCHOR,)
    assert claimed.pending_relic_reward_source is None
