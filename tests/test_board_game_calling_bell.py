"""Calling Bell offers three relics before its single Curse."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, Resource, Trigger,
                           begin_combat, claim_relic_reward, equip_relic,
                           new_run, skip_relic_reward)
from spire_rl.game.content.board_game.cards import INJURY
from spire_rl.game.content.board_game.relics import (ANCHOR, BLOOD_VIAL,
                                                      CALLING_BELL, OLD_COIN,
                                                      OMAMORI, RELICS)


def test_calling_bell_claims_three_relics_then_gains_one_curse():
    run = new_run((), {}, player_hp=10,
                  relic_deck=(ANCHOR.key, OLD_COIN.key, BLOOD_VIAL.key),
                  curse_deck=(INJURY.key,))
    offered = equip_relic(run, CALLING_BELL)
    assert offered.pending_relic_rewards == (ANCHOR.key, OLD_COIN.key, BLOOD_VIAL.key)
    assert offered.deck == ()
    assert CALLING_BELL not in offered.relics
    with pytest.raises(ValueError, match="resolve relic rewards"):
        begin_combat(offered, EnemyDefinition("dummy", 5, 0))
    first = claim_relic_reward(offered, 0)
    second = claim_relic_reward(first, 0)
    closed = claim_relic_reward(second, 0)
    assert closed.pending_relic_rewards == ()
    assert closed.deck == (INJURY.key,)
    assert closed.curse_deck == ()
    assert (ANCHOR, OLD_COIN, BLOOD_VIAL) == closed.relics
    assert closed.gold == 10
    assert offered.deck == ()


def test_calling_bell_skipped_rewards_still_give_curse_and_omamori_prevents_it():
    run = new_run((), {}, player_hp=10, relics=(OMAMORI,),
                  relic_deck=(ANCHOR.key,), curse_deck=(INJURY.key,))
    offered = equip_relic(run, CALLING_BELL)
    assert offered.pending_relic_rewards == (ANCHOR.key,) * 3
    for _ in range(3):
        offered = skip_relic_reward(offered, 0)
    assert offered.pending_relic_rewards == ()
    assert offered.deck == ()
    assert offered.curse_deck == ()
    assert offered.relics == (OMAMORI,)


def test_calling_bell_representation_records_ordered_reward_and_curse_effects():
    assert RELICS[CALLING_BELL.key] is CALLING_BELL
    assert CALLING_BELL.triggered_effects[0].trigger == Trigger.EQUIP
    assert CALLING_BELL.triggered_effects[1].trigger == Trigger.RELIC_REWARDS_RESOLVED
    tokens = mechanic_tokens(CALLING_BELL)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               and token.resource == Resource.OWNED_RELICS for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
