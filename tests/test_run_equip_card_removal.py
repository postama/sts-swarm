"""Equip-time card removal takes explicit choices and resolves removal effects."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardDefinition, CardRarity, Effect, EffectType,
                           RelicDefinition, Resource, RoomKind, Target, Trigger,
                           TriggeredEffect, claim_relic_reward, enter_room,
                           equip_relic, new_run, open_shop, purchase_shop_relic,
                           remove_deck_card)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED, PARASITE, STRIKE_RED
from spire_rl.game.content.board_game.relics import ANCHOR


REMOVE_TWO = RelicDefinition("remove-two", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 2, Target.SELF),
    )),
), consumed_on_equip=True)


def test_equip_removes_chosen_physical_cards_and_consumes_relic():
    state = new_run((STRIKE_RED.key, DEFEND_RED.key, PARASITE.key), CARDS,
                    player_hp=5)
    result = equip_relic(state, REMOVE_TWO, remove_card_indices=(2, 0))
    assert result.deck == (DEFEND_RED.key,)
    assert result.player_hp == 3
    assert result.relics == ()
    assert (state.deck, state.player_hp, state.relics) == (
        (STRIKE_RED.key, DEFEND_RED.key, PARASITE.key), 5, ())
    with pytest.raises(ValueError, match="required number"):
        equip_relic(state, REMOVE_TWO)
    with pytest.raises(ValueError, match="distinct"):
        equip_relic(state, REMOVE_TWO, remove_card_indices=(0, 0))


def test_equip_removes_all_when_fewer_than_requested():
    state = new_run((PARASITE.key,), CARDS, player_hp=5)
    result = equip_relic(state, REMOVE_TWO)
    assert (result.deck, result.player_hp, result.relics) == ((), 3, ())
    empty = new_run((), CARDS, player_hp=5)
    assert equip_relic(empty, REMOVE_TWO).deck == ()


@pytest.mark.parametrize("room", [RoomKind.SHOP, RoomKind.TREASURE])
def test_relic_acquisition_passes_through_equip_card_choices(room):
    relic = replace(REMOVE_TWO, key=ANCHOR.key)
    deck = (STRIKE_RED.key, DEFEND_RED.key, PARASITE.key)
    run = new_run(deck, CARDS, player_hp=5, gold=10,
                  character=BoardGameClass.IRONCLAD,
                  relic_deck=(relic.key,), relic_catalog={relic.key: relic})
    state = enter_room(run, room)
    if room == RoomKind.SHOP:
        state = open_shop(state)
        acquire = purchase_shop_relic
    else:
        acquire = claim_relic_reward

    with pytest.raises(ValueError, match="required number"):
        acquire(state, 0)

    result = acquire(state, 0, remove_card_indices=(2, 0))
    assert state.deck == deck and state.gold == 10
    assert (result.deck, result.player_hp) == ((DEFEND_RED.key,), 3)
    assert result.gold == (5 if room == RoomKind.SHOP else 10)
    assert result.relic_deck == result.relics == ()
    assert result.shop_relics == result.pending_relic_rewards == ()


def test_equip_removal_count_consumption_and_resource_are_encoded():
    tokens = mechanic_tokens(REMOVE_TWO)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount > 0 for token in tokens)
    assert any(token.kind == 152 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(REMOVE_TWO).shape == (16,)


def test_equip_removal_filters_rarity_for_selection_and_encoding():
    common = CardDefinition("common", 0, (), rarity=CardRarity.COMMON)
    rare = CardDefinition("rare", 0, (), rarity=CardRarity.RARE)
    effect = Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF,
                    allowed_card_rarities=(CardRarity.COMMON,))
    relic = RelicDefinition("remove-common", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (effect,)),
    ))
    state = new_run((rare.key, common.key, common.key),
                    {common.key: common, rare.key: rare}, player_hp=10)

    with pytest.raises(ValueError, match="purgeable deck indices"):
        equip_relic(state, relic, remove_card_indices=(0,))
    assert equip_relic(state, relic, remove_card_indices=(2,)).deck == (rare.key, common.key)
    assert any(token.resource == Resource.MASTER_DECK_CARDS
               and token.card_rarity == CardRarity.COMMON for token in mechanic_tokens(relic))


def test_equip_removal_effect_requires_positive_self_target():
    with pytest.raises(ValueError, match="positive count"):
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="positive count"):
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 2, Target.ENEMY)


def test_equip_only_selects_purgeable_cards():
    locked = CardDefinition("locked", 0, (), purgeable=False)
    cards = {**CARDS, locked.key: locked}
    state = new_run((locked.key, STRIKE_RED.key, PARASITE.key), cards,
                    player_hp=5)
    result = equip_relic(state, REMOVE_TWO)
    assert (result.deck, result.player_hp) == ((locked.key,), 3)
    with pytest.raises(ValueError, match="cannot be removed"):
        remove_deck_card(state, 0)
    with pytest.raises(ValueError, match="purgeable"):
        equip_relic(state, REMOVE_TWO, remove_card_indices=(0, 1))
    tokens = mechanic_tokens(locked)
    assert any(token.kind == 153 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(locked).shape == (16,)
