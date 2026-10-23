"""Tiny House creates four independently claimable board-game rewards."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource, RunRegion, Trigger,
                           advance_region,
                           claim_gold_reward, claim_normal_card_choice,
                           claim_potion_reward, claim_upgrade_reward,
                           equip_relic, new_run, open_normal_card_pack,
                           skip_gold_reward, skip_normal_card_pack,
                           skip_potion_reward, skip_upgrade_reward)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import RELICS, TINY_HOUSE


def _run():
    return new_run((STRIKE_RED.key,), CARDS, player_hp=7, player_max_hp=10,
                   character=BoardGameClass.IRONCLAD,
                   floor_number=2,
                   normal_reward_deck=("BGCleave", "BGAnger", "BGFlex"),
                   potion_deck=("BGBlock Potion",))


def test_tiny_house_offers_card_potion_gold_and_upgrade_then_discards():
    run = _run()
    offered = equip_relic(run, TINY_HOUSE)
    assert TINY_HOUSE not in offered.relics
    assert offered.pending_normal_card_packs == 1
    assert tuple(p.key for p in offered.pending_potion_rewards) == (
        "BGBlock Potion",)
    assert offered.pending_gold_rewards == (3,)
    assert offered.pending_upgrade_rewards == 1
    assert (offered.player_hp, offered.gold) == (7, 0)

    upgraded = claim_upgrade_reward(offered, 0)
    paid = claim_gold_reward(upgraded)
    potion = claim_potion_reward(paid, 0)
    opened = open_normal_card_pack(potion)
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck == (STRIKE_RED.upgrade.key, "BGCleave")
    assert claimed.gold == 3
    assert tuple(p.key for p in claimed.potions) == ("BGBlock Potion",)
    assert claimed.normal_reward_deck == ("BGAnger", "BGFlex")
    assert claimed.pending_normal_card_packs == 0
    assert claimed.pending_gold_rewards == ()
    assert claimed.pending_upgrade_rewards == 0


def test_tiny_house_can_skip_each_reward():
    offered = equip_relic(_run(), TINY_HOUSE)
    skipped = skip_normal_card_pack(offered)
    skipped = skip_potion_reward(skipped, 0)
    skipped = skip_gold_reward(skipped)
    skipped = skip_upgrade_reward(skipped)
    assert skipped.deck == offered.deck
    assert skipped.normal_reward_deck == offered.normal_reward_deck
    assert skipped.gold == 0 and skipped.potions == ()


def test_skipped_tiny_house_potion_does_not_reappear_in_next_act():
    offered = equip_relic(_run(), TINY_HOUSE)
    skipped = skip_potion_reward(offered, 0)
    skipped = skip_normal_card_pack(skipped)
    skipped = skip_gold_reward(skipped)
    skipped = skip_upgrade_reward(skipped)
    city = advance_region(skipped, RunRegion.CITY)
    assert city.pending_potion_rewards == ()
    assert city.potions == ()
    assert city.potion_deck == skipped.potion_deck


def test_tiny_house_registered_with_source_order_and_resources():
    assert RELICS[TINY_HOUSE.key] is TINY_HOUSE
    assert TINY_HOUSE.triggered_effects[0].trigger == Trigger.EQUIP
    assert [(effect.type, effect.amount)
            for effect in TINY_HOUSE.triggered_effects[0].effects] == [
                (EffectType.OFFER_NORMAL_CARD_PACKS, 1),
                (EffectType.GAIN_RANDOM_POTIONS, 1),
                (EffectType.OFFER_GOLD_REWARD, 3),
                (EffectType.OFFER_MASTER_DECK_CARD_UPGRADE, 1)]
    resources = {token.resource for token in mechanic_tokens(TINY_HOUSE)
                 if token.effect_type == EffectType.OFFER_GOLD_REWARD}
    assert resources == {Resource.PLAYER_GOLD}
    encoded_effects = {token.effect_type for token in mechanic_tokens(TINY_HOUSE)}
    assert {EffectType.OFFER_NORMAL_CARD_PACKS,
            EffectType.GAIN_RANDOM_POTIONS,
            EffectType.OFFER_GOLD_REWARD,
            EffectType.OFFER_MASTER_DECK_CARD_UPGRADE} <= encoded_effects
