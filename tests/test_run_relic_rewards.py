"""Relic reward draws and post-reward timing use shared run mechanics."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, RelicDefinition, Resource, Target,
                           Trigger, TriggeredEffect, claim_relic_reward,
                           equip_relic, new_run, skip_relic_reward)
from spire_rl.game.content.board_game.relics import ANCHOR, BLOOD_VIAL


REWARD_SOURCE = RelicDefinition("test reward source", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 2, Target.SELF),
    )),
    TriggeredEffect(Trigger.RELIC_REWARDS_RESOLVED, 1.0, (
        Effect(EffectType.GAIN_GOLD, 3, Target.SELF),
    )),
))


def test_relic_rewards_can_be_claimed_or_skipped_before_followup():
    state = new_run((), {}, player_hp=10,
                    relic_deck=(ANCHOR.key, BLOOD_VIAL.key),
                    relic_catalog={ANCHOR.key: ANCHOR, BLOOD_VIAL.key: BLOOD_VIAL})
    offered = equip_relic(state, REWARD_SOURCE)
    assert offered.pending_relic_rewards == (ANCHOR.key, BLOOD_VIAL.key)
    assert offered.relic_deck == (ANCHOR.key, BLOOD_VIAL.key)
    assert offered.gold == 0
    first = claim_relic_reward(offered, 0)
    assert first.pending_relic_rewards == (BLOOD_VIAL.key,)
    assert first.gold == 0
    assert ANCHOR in first.relics
    closed = skip_relic_reward(first, 0)
    assert closed.pending_relic_rewards == ()
    assert closed.pending_relic_reward_source is None
    assert closed.gold == 3
    assert BLOOD_VIAL not in closed.relics
    assert state.relics == ()


def test_unmapped_relic_reward_remains_explicit():
    state = new_run((), {}, player_hp=10, relic_deck=("BGTheCourier",),
                    relic_catalog={})
    offered = equip_relic(state, REWARD_SOURCE)
    with pytest.raises(NotImplementedError, match="BGTheCourier"):
        claim_relic_reward(offered, 0)
    assert skip_relic_reward(skip_relic_reward(offered, 0), 0).gold == 3


def test_consumed_reward_source_still_runs_closure_effect():
    consumed = RelicDefinition("one-shot reward source", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (
            Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 1, Target.SELF),
        )),
        TriggeredEffect(Trigger.RELIC_REWARDS_RESOLVED, 1.0, (
            Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
        )),
    ), consumed_on_equip=True)
    state = new_run((), {}, player_hp=10, relic_deck=(ANCHOR.key,))
    offered = equip_relic(state, consumed)
    assert consumed not in offered.relics
    closed = skip_relic_reward(offered, 0)
    assert closed.gold == 2
    assert closed.relics == ()


def test_relic_reward_count_is_typed_and_encoded():
    tokens = mechanic_tokens(REWARD_SOURCE)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               and token.resource == Resource.OWNED_RELICS
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
    assert any(token.trigger == Trigger.RELIC_REWARDS_RESOLVED for token in tokens)
    with pytest.raises(ValueError, match="random relic rewards"):
        Effect(EffectType.GAIN_RANDOM_RELIC_REWARDS, 0, Target.SELF)
