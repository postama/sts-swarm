"""Independent card, potion, gold, and upgrade rewards on relic equip."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, EnemyDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect, begin_combat, claim_gold_reward,
                           claim_potion_reward, claim_upgrade_reward,
                           equip_relic, new_run, open_normal_card_pack,
                           skip_gold_reward, skip_normal_card_pack,
                           skip_potion_reward, skip_upgrade_reward)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.potions import POTIONS
from spire_rl.game.content.board_game.relics import ECTOPLASM


BUNDLE = RelicDefinition("test-reward-bundle", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
        Effect(EffectType.OFFER_GOLD_REWARD, 3, Target.SELF),
        Effect(EffectType.OFFER_MASTER_DECK_CARD_UPGRADE, 1, Target.SELF),
    )),
), consumed_on_equip=True)


def _run(*, relics=()):
    return new_run((STRIKE_RED.key,), CARDS, player_hp=10,
                   character=BoardGameClass.IRONCLAD, relics=relics,
                   normal_reward_deck=("BGCleave", "BGAnger", "BGFlex"),
                   potion_deck=("BGBlock Potion",))


def test_bundle_rewards_can_be_claimed_independently():
    offered = equip_relic(_run(), BUNDLE)
    assert offered.pending_normal_card_packs == 1
    assert tuple(p.key for p in offered.pending_potion_rewards) == (
        POTIONS["BGBlock Potion"].key,)
    assert offered.pending_gold_rewards == (3,)
    assert offered.pending_upgrade_rewards == 1
    with pytest.raises(ValueError, match="potion rewards"):
        begin_combat(offered, EnemyDefinition("dummy", 5, 0))
    upgraded = claim_upgrade_reward(offered, 0)
    assert upgraded.deck == (STRIKE_RED.upgrade.key,)
    gold = claim_gold_reward(upgraded)
    assert gold.gold == 3
    potion = claim_potion_reward(gold, 0)
    assert tuple(p.key for p in potion.potions) == (POTIONS["BGBlock Potion"].key,)
    opened = open_normal_card_pack(potion)
    closed = skip_normal_card_pack(opened)
    assert closed.pending_normal_card_packs == 0
    assert begin_combat(closed, EnemyDefinition("dummy", 5, 0)).player_hp == 10


def test_bundle_rewards_are_skippable_and_ectoplasm_prevents_claimed_gold():
    offered = equip_relic(_run(relics=(ECTOPLASM,)), BUNDLE)
    assert claim_gold_reward(offered).gold == 0
    skipped = skip_gold_reward(offered)
    skipped = skip_upgrade_reward(skipped)
    skipped = skip_potion_reward(skipped, 0)
    skipped = skip_normal_card_pack(skipped)
    assert skipped.gold == 0 and skipped.deck == offered.deck
    assert skipped.pending_potion_rewards == ()
    assert skipped.pending_gold_rewards == ()
    assert skipped.pending_upgrade_rewards == 0
    assert skipped.pending_normal_card_packs == 0


def test_bundle_encoder_relates_rewards_to_run_resources():
    tokens = mechanic_tokens(BUNDLE)
    by_effect = {kind: {token.resource for token in tokens if token.effect_type == kind}
                 for kind in (EffectType.OFFER_NORMAL_CARD_PACKS,
                              EffectType.GAIN_RANDOM_POTIONS,
                              EffectType.OFFER_GOLD_REWARD,
                              EffectType.OFFER_MASTER_DECK_CARD_UPGRADE)}
    assert by_effect[EffectType.OFFER_NORMAL_CARD_PACKS] == {
        Resource.NORMAL_REWARD_CARDS, Resource.MASTER_DECK_CARDS}
    assert by_effect[EffectType.GAIN_RANDOM_POTIONS] == {Resource.OWNED_POTIONS}
    assert by_effect[EffectType.OFFER_GOLD_REWARD] == {Resource.PLAYER_GOLD}
    assert by_effect[EffectType.OFFER_MASTER_DECK_CARD_UPGRADE] == {
        Resource.MASTER_DECK_CARDS}
    with pytest.raises(ValueError, match="gold reward"):
        Effect(EffectType.OFFER_GOLD_REWARD, 0, Target.SELF)
    with pytest.raises(ValueError, match="upgrade reward"):
        Effect(EffectType.OFFER_MASTER_DECK_CARD_UPGRADE, 0, Target.SELF)
