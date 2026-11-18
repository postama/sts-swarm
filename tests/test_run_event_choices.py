"""Shared run-event choices use ordered effects and one event-room action."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardDefinition, CardRarity, CardTag,
                           Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, STRIKE_RED


EVENT = EventDefinition("test event", (
    EventOptionDefinition("risky", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.HEAL, 3, Target.SELF),
        Effect(EffectType.GAIN_GOLD, 4, Target.SELF),
    )),
    EventOptionDefinition("leave"),
))


def test_event_choice_resolves_effects_in_order_and_only_once():
    state = enter_room(new_run((), {}, player_hp=10, gold=1), RoomKind.EVENT)
    started = start_event(state, EVENT)
    chosen = choose_event_option(started, "risky")
    assert (chosen.player_hp, chosen.gold) == (10, 5)
    assert chosen.event_resolved and chosen.active_event is None
    assert started.player_hp == 10 and started.gold == 1
    with pytest.raises(ValueError, match="no active event"):
        choose_event_option(chosen, "leave")
    with pytest.raises(ValueError, match="unresolved event room"):
        start_event(chosen, EVENT)
    with pytest.raises(ValueError, match="unknown event option"):
        choose_event_option(started, "missing")


@pytest.mark.parametrize(("effect_type", "filters", "error"), [
    (EffectType.REMOVE_MASTER_DECK_CARDS, {"allowed_card_rarities": (CardRarity.RARE,)},
     "card of an allowed rarity"),
    (EffectType.TRANSFORM_MASTER_DECK_CARDS, {}, "replacement deck is empty"),
])
def test_character_excluded_deck_effect_does_not_gate_event_choice(effect_type, filters, error):
    effect = Effect(effect_type, 1, Target.SELF, excludes_character=BoardGameClass.DEFECT,
                    **filters)
    event = EventDefinition("conditional deck service", (
        EventOptionDefinition("accept", (effect, Effect(EffectType.GAIN_GOLD, 1, Target.SELF))),
    ))
    card = CardDefinition("common-card", 0, (), rarity=CardRarity.COMMON)

    def start(character):
        run = new_run((card.key,), {card.key: card}, player_hp=10, gold=0,
                      character=character, normal_reward_deck=())
        return start_event(enter_room(run, RoomKind.EVENT), event)

    excluded = start(BoardGameClass.DEFECT)
    assert available_event_options(excluded) == ("accept",)
    resolved = choose_event_option(excluded, "accept")
    assert (resolved.deck, resolved.gold) == ((card.key,), 1)
    assert any(token.excluded_character == BoardGameClass.DEFECT
               for token in mechanic_tokens(event))

    included = start(BoardGameClass.IRONCLAD)
    assert available_event_options(included) == ()
    with pytest.raises(ValueError, match=error):
        choose_event_option(included, "accept")


def test_defeated_run_has_no_event_choices():
    started = start_event(enter_room(new_run((), {}, player_hp=1),
                                     RoomKind.EVENT), EVENT)
    defeated = replace(started, player_hp=0)
    assert available_event_options(defeated) == ()
    with pytest.raises(ValueError, match="defeated run"):
        choose_event_option(defeated, "leave")


def test_event_representation_preserves_options_and_shared_resources():
    tokens = mechanic_tokens(EVENT)
    assert sum(token.kind == 190 for token in tokens) == 2
    assert [token.effect_type for token in tokens if token.kind == 5] == [
        EffectType.LOSE_HP, EffectType.HEAL, EffectType.GAIN_GOLD]
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD for token in tokens)
    renamed = EventDefinition("renamed", (
        EventOptionDefinition("different", EVENT.options[0].effects),
        EventOptionDefinition("elsewhere"),
    ))
    assert mechanic_tokens(renamed) == tokens
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(EVENT).shape == (16,)


def test_event_removal_reuses_master_deck_choice_validation():
    event = EventDefinition("removal", (EventOptionDefinition("remove", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),))
    state = start_event(enter_room(new_run((STRIKE_RED.key, STRIKE_RED.key),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5), RoomKind.EVENT), event)
    with pytest.raises(ValueError, match="choose the required number"):
        choose_event_option(state, "remove")
    removed = choose_event_option(state, "remove", remove_card_indices=(1,))
    assert (removed.player_hp, removed.deck) == (3, (STRIKE_RED.key,))
    assert state.player_hp == 5 and len(state.deck) == 2


def test_paid_event_choice_requires_gold_and_exposes_cost_to_encoder():
    event = EventDefinition("paid", (
        EventOptionDefinition("pay", (
            Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        ), min_gold=2),
        EventOptionDefinition("leave"),
    ))
    poor = start_event(enter_room(new_run((), {}, player_hp=5, gold=1),
                                  RoomKind.EVENT), event)
    assert available_event_options(poor) == ("leave",)
    with pytest.raises(ValueError, match="requires more gold"):
        choose_event_option(poor, "pay")
    rich = start_event(enter_room(new_run((), {}, player_hp=5, gold=3),
                                  RoomKind.EVENT), event)
    assert available_event_options(rich) == ("pay", "leave")
    assert choose_event_option(rich, "pay").gold == 1
    tokens = mechanic_tokens(event)
    assert any(token.kind == 191 and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(2) for token in tokens)


def test_event_transform_uses_shared_physical_reward_deck():
    event = EventDefinition("transform", (EventOptionDefinition("transform", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 1, Target.SELF),
    )),))
    state = start_event(enter_room(new_run((STRIKE_RED.key,),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5,
                                           normal_reward_deck=(ANGER.key,),
                                           reward_card_catalog={ANGER.key: ANGER}),
                                   RoomKind.EVENT), event)
    transformed = choose_event_option(state, "transform")
    assert transformed.deck == (ANGER.key,)
    assert STRIKE_RED.key not in transformed.deck
    assert transformed.event_resolved
    assert state.deck == (STRIKE_RED.key,)
    assert any(token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(event))


def test_event_can_upgrade_first_tagged_master_deck_card():
    event = EventDefinition("upgrade", (EventOptionDefinition("upgrade", (
        Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
    )),))
    state = start_event(enter_room(new_run((STRIKE_RED.key, STRIKE_RED.key),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5), RoomKind.EVENT), event)
    upgraded = choose_event_option(state, "upgrade")
    assert upgraded.deck == (STRIKE_RED.upgrade.key, STRIKE_RED.key)
    assert state.deck == (STRIKE_RED.key, STRIKE_RED.key)
    assert any(token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
               and token.card_tag == CardTag.STARTER_STRIKE
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(event))


def test_event_can_upgrade_one_chosen_master_deck_card():
    event = EventDefinition("chosen upgrade", (EventOptionDefinition("upgrade", (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),))
    state = start_event(enter_room(new_run((STRIKE_RED.key, STRIKE_RED.key),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5), RoomKind.EVENT), event)
    with pytest.raises(ValueError, match="choose the required number"):
        choose_event_option(state, "upgrade")
    upgraded = choose_event_option(state, "upgrade", upgrade_card_indices=(1,))
    assert upgraded.deck == (STRIKE_RED.key, STRIKE_RED.upgrade.key)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(event))


def test_event_option_requires_enough_transformable_deck_cards():
    event = EventDefinition("two cards", (EventOptionDefinition("transform", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2, Target.SELF),
    ), min_transformable_cards=2), EventOptionDefinition("leave")))
    state = start_event(enter_room(new_run((STRIKE_RED.key,),
                                           {STRIKE_RED.key: STRIKE_RED},
                                           player_hp=5), RoomKind.EVENT), event)
    assert available_event_options(state) == ("leave",)
    with pytest.raises(ValueError, match="requires more transformable cards"):
        choose_event_option(state, "transform")
    assert any(token.kind == 192 and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(event))


def test_event_option_can_require_an_upgradable_card():
    event = EventDefinition("upgrade requirement", (
        EventOptionDefinition("upgrade", (
            Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
        ), min_upgradable_cards=1),
        EventOptionDefinition("leave"),
    ))
    state = start_event(enter_room(new_run((), {}, player_hp=5),
                                   RoomKind.EVENT), event)
    assert available_event_options(state) == ("leave",)
    with pytest.raises(ValueError, match="requires more upgradable cards"):
        choose_event_option(state, "upgrade")
    assert any(token.kind == 193 and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(event))
