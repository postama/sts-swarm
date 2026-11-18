import pytest

from spire_rl.game import (CardDefinition, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RoomKind, Target, available_event_options,
                           choose_event_option, enter_room, new_run, start_event)


UPGRADED = CardDefinition("upgraded", 0, ())
UPGRADABLE = CardDefinition("upgradable", 0, (), upgrade=UPGRADED)
FILLER = CardDefinition("filler", 0, ())
EVENT = EventDefinition("deck-service", (
    EventOptionDefinition("service", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=2, min_upgradable_cards=1),
    EventOptionDefinition("upgrade", (
        Effect(EffectType.LOSE_GOLD, 2, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), min_gold=2),
    EventOptionDefinition("leave", ()),
))


def _event(*deck, bottled=()):
    cards = {card.key: card for card in (UPGRADABLE, FILLER)}
    return start_event(enter_room(new_run(deck, cards, gold=2, player_hp=10,
                                         bottled_deck_indices=frozenset(bottled)),
                                  RoomKind.EVENT), EVENT)


def test_combined_service_is_hidden_if_removal_leaves_no_valid_upgrade():
    state = _event(UPGRADABLE.key)
    assert available_event_options(state) == ("upgrade", "leave")
    with pytest.raises(ValueError, match="upgradable"):
        choose_event_option(state, "service")


def test_combined_service_rejects_removing_the_only_upgradable_card():
    state = _event(UPGRADABLE.key, FILLER.key)
    assert "service" in available_event_options(state)
    with pytest.raises(ValueError, match="upgradable"):
        choose_event_option(state, "service", remove_card_indices=(0,))
    assert state.gold == 2
    result = choose_event_option(state, "service", remove_card_indices=(1,))
    assert result.deck == (UPGRADED.key,)
    assert result.gold == 0


def test_paid_removal_is_unavailable_when_all_cards_are_bottled():
    state = _event(UPGRADABLE.key, FILLER.key, bottled=(0, 1))
    assert available_event_options(state) == ("upgrade", "leave")
    with pytest.raises(ValueError, match="removable"):
        choose_event_option(state, "service")
    assert state.gold == 2


def test_paid_upgrade_requires_an_eligible_card_but_can_upgrade_a_bottled_one():
    no_upgrade = _event(FILLER.key)
    assert available_event_options(no_upgrade) == ("leave",)
    with pytest.raises(ValueError, match="upgradable"):
        choose_event_option(no_upgrade, "upgrade")
    assert no_upgrade.gold == 2

    bottled = _event(UPGRADABLE.key, bottled=(0,))
    assert "upgrade" in available_event_options(bottled)
    assert choose_event_option(bottled, "upgrade").deck == (UPGRADED.key,)
