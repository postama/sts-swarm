"""Equip effects can upgrade chosen physical master-deck cards."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, CardKind, Effect, EffectType,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect, activate_run_relic, equip_relic,
                           new_run)
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_RED,
                                                      PARASITE, STRIKE_RED)

UPGRADE_THREE = RelicDefinition("test-upgrade-three", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 3, Target.SELF),
    )),
), consumed_on_equip=True)


def test_equip_upgrades_chosen_physical_cards_and_preserves_duplicates() -> None:
    state = new_run((STRIKE_RED.key, STRIKE_RED.key, DEFEND_RED.key,
                     PARASITE.key, DEFEND_RED.key), CARDS, player_hp=10)
    upgraded = equip_relic(state, UPGRADE_THREE,
                           upgrade_card_indices=(0, 1, 4))
    assert upgraded.deck == (STRIKE_RED.upgrade.key, STRIKE_RED.upgrade.key,
                             DEFEND_RED.key, PARASITE.key, DEFEND_RED.upgrade.key)
    assert upgraded.cards[STRIKE_RED.upgrade.key] is STRIKE_RED.upgrade
    assert upgraded.relics == ()
    assert state.deck[0] == STRIKE_RED.key


def test_auto_upgrade_when_at_most_three_cards_eligible() -> None:
    state = new_run((STRIKE_RED.key, PARASITE.key, DEFEND_RED.key), CARDS,
                    player_hp=10)
    upgraded = equip_relic(state, UPGRADE_THREE)
    assert upgraded.deck == (STRIKE_RED.upgrade.key, PARASITE.key,
                             DEFEND_RED.upgrade.key)


def test_upgrade_selection_rejects_duplicate_ineligible_and_wrong_count() -> None:
    state = new_run((STRIKE_RED.key, STRIKE_RED.key, DEFEND_RED.key,
                     PARASITE.key, DEFEND_RED.key), CARDS, player_hp=10)
    for choice in (None, (0, 0, 1), (0, 1, 3), (0, 1)):
        with pytest.raises(ValueError):
            equip_relic(state, UPGRADE_THREE, upgrade_card_indices=choice)
    assert state.relics == ()
    with pytest.raises(ValueError, match="does not offer"):
        equip_relic(state, RelicDefinition("plain", ()),
                    upgrade_card_indices=(0, 1, 2))


def test_upgrade_effect_encodes_deck_resource_and_count() -> None:
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(UPGRADE_THREE))
    with pytest.raises(ValueError, match="master-deck upgrade"):
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 0, Target.SELF)
    with pytest.raises(ValueError, match="master-deck upgrade"):
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 3, Target.ENEMY)


def test_equip_upgrade_filters_card_kind_for_selection_and_encoding() -> None:
    effect = Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF,
                    required_card_kind=CardKind.SKILL)
    relic = RelicDefinition("upgrade-skill", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (effect,)),
    ))
    state = new_run((STRIKE_RED.key, DEFEND_RED.key, DEFEND_RED.key), CARDS, player_hp=10)

    with pytest.raises(ValueError, match="upgradable deck indices"):
        equip_relic(state, relic, upgrade_card_indices=(0,))
    upgraded = equip_relic(state, relic, upgrade_card_indices=(2,))
    assert upgraded.deck == (STRIKE_RED.key, DEFEND_RED.key, DEFEND_RED.upgrade.key)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.card_kind == CardKind.SKILL for token in mechanic_tokens(relic))


@pytest.mark.parametrize("on_equip", [True, False], ids=["equip", "activation"])
def test_relic_upgrade_skips_choices_for_excluded_character(on_equip: bool) -> None:
    effect = Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF,
                    excludes_character=BoardGameClass.DEFECT)
    relic = (RelicDefinition("restricted-upgrade", (
        TriggeredEffect(Trigger.EQUIP, 1.0, (effect,)),
    )) if on_equip else RelicDefinition("restricted-upgrade", (),
                                        run_active_effects=(effect,)))
    deck = (STRIKE_RED.key, DEFEND_RED.key)
    excluded = new_run(deck, CARDS, player_hp=10, character=BoardGameClass.DEFECT)
    included = new_run(deck, CARDS, player_hp=10, character=BoardGameClass.IRONCLAD)
    def apply_upgrade(state, **choice):
        if on_equip:
            return equip_relic(state, relic, **choice)
        return activate_run_relic(equip_relic(state, relic), 0, **choice)

    assert apply_upgrade(excluded).deck == deck
    with pytest.raises(ValueError, match="does not offer deck upgrades"):
        apply_upgrade(excluded, upgrade_card_indices=(0,))
    with pytest.raises(ValueError, match="required number"):
        apply_upgrade(included)
    assert apply_upgrade(included, upgrade_card_indices=(0,)).deck == (
        STRIKE_RED.upgrade.key, DEFEND_RED.key)
    assert any(token.excluded_character == BoardGameClass.DEFECT
               for token in mechanic_tokens(relic))
