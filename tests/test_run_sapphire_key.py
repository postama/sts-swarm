"""Sapphire Key trades use Elite and Merchant relics, as printed on page 22."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, BoardGameClass, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, begin_combat,
                           claim_relic_reward, claim_sapphire_key,
                           claim_sapphire_key_from_shop, enter_room,
                           finish_combat, new_run, open_shop, skip_relic_reward,
                           skip_sapphire_key)
from spire_rl.game.act_keys import (SAPPHIRE_KEY_ELITE_CHOICE,
                                    SAPPHIRE_KEY_MERCHANT_CHOICE)
from spire_rl.game.content.board_game.relics import ANCHOR


def _run(*, act_keys=frozenset()):
    return new_run((), {}, player_hp=10,
                   relic_deck=(ANCHOR.key,),
                   relic_catalog={ANCHOR.key: ANCHOR},
                   act_keys=act_keys)


def _elite_offer(*, act_keys=frozenset()):
    entered = enter_room(_run(act_keys=act_keys), RoomKind.ELITE)
    combat = begin_combat(entered, EnemyDefinition("probe elite", 1, 0))
    combat.enemy_hp = 0
    return finish_combat(entered, combat, encounter_reward=EncounterRewardDefinition(
        "elite relic probe", relic=True))


def test_treasure_relic_is_not_a_sapphire_key_offer():
    offered = enter_room(_run(), RoomKind.TREASURE)
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    assert not offered.pending_sapphire_key
    with pytest.raises(ValueError, match="no Sapphire Key"):
        claim_sapphire_key(offered)
    relic = claim_relic_reward(offered, 0)
    assert relic.relics == (ANCHOR,)
    assert relic.act_keys == frozenset()


def test_skipping_either_offer_preserves_the_other_choice():
    offered = _elite_offer()
    skipped_relic = skip_relic_reward(offered, 0)
    assert skipped_relic.pending_relic_rewards == ()
    assert skipped_relic.pending_sapphire_key
    assert skipped_relic.pending_sapphire_relic_index is None
    with pytest.raises(ValueError, match="Sapphire Key choice"):
        enter_room(skipped_relic, RoomKind.EVENT)
    assert claim_sapphire_key(skipped_relic).act_keys == frozenset({ActKey.SAPPHIRE})
    declined_key = skip_sapphire_key(offered)
    assert declined_key.pending_relic_rewards == (ANCHOR.key,)
    assert not declined_key.pending_sapphire_key
    assert claim_relic_reward(declined_key, 0).relics == (ANCHOR,)


def test_elite_relic_reward_can_be_traded_for_sapphire_key():
    offered = _elite_offer()
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    assert offered.pending_sapphire_key
    assert offered.pending_sapphire_relic_index == 0
    taken = claim_sapphire_key(offered)
    assert taken.act_keys == frozenset({ActKey.SAPPHIRE})
    assert taken.relics == ()
    assert taken.pending_relic_reward_source is None
    assert claim_relic_reward(offered, 0).act_keys == frozenset()
    assert not _elite_offer(act_keys=frozenset({ActKey.SAPPHIRE})).pending_sapphire_key


def test_merchant_key_discards_one_revealed_relic_without_spending_gold():
    run = new_run((), {}, player_hp=10, gold=0,
                  character=BoardGameClass.IRONCLAD,
                  relic_deck=("BGAnchor", "BGAkabeko", "BGBlood Vial"))
    shop = open_shop(enter_room(run, RoomKind.SHOP))
    keys = tuple(offer.relic_key for offer in shop.shop_relics)
    traded = claim_sapphire_key_from_shop(shop, 1)
    assert traded.act_keys == frozenset({ActKey.SAPPHIRE})
    assert traded.gold == 0 and traded.relics == ()
    assert tuple(offer.relic_key for offer in traded.shop_relics) == (
        keys[0], keys[2])
    assert traded.relic_deck == shop.relic_deck
    with pytest.raises(ValueError, match="already obtained"):
        claim_sapphire_key_from_shop(traded, 0)
    with pytest.raises(ValueError, match="open shop"):
        claim_sapphire_key_from_shop(run, 0)


def test_elite_without_relic_reward_has_no_sapphire_offer():
    entered = enter_room(_run(), RoomKind.ELITE)
    combat = begin_combat(entered, EnemyDefinition("probe elite", 1, 0))
    combat.enemy_hp = 0
    finished = finish_combat(
        entered, combat, encounter_reward=EncounterRewardDefinition("no relic"))
    assert finished.pending_relic_rewards == ()
    assert not finished.pending_sapphire_key


def test_key_choice_inputs_show_room_relic_cost_and_key_gain():
    for choice, room in ((SAPPHIRE_KEY_ELITE_CHOICE, RoomKind.ELITE),
                         (SAPPHIRE_KEY_MERCHANT_CHOICE, RoomKind.SHOP)):
        tokens = mechanic_tokens(choice)
        assert any(token.kind == 257 and token.room_kind == room
                   and token.resource == Resource.RUN_ROOM for token in tokens)
        offer_resource = (Resource.SHOP_RELIC_OFFERS if room == RoomKind.SHOP
                          else Resource.RELIC_REWARD_OPTIONS)
        assert any(token.kind == 258
                   and token.resource == offer_resource
                   and token.amount == math.log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ACT_KEY
                   and token.resource == Resource.ACT_KEYS
                   and token.act_key == ActKey.SAPPHIRE for token in tokens)
    assert SemanticEntityEncoder()((SAPPHIRE_KEY_ELITE_CHOICE,
                                    SAPPHIRE_KEY_MERCHANT_CHOICE)).shape == (2, 64)
