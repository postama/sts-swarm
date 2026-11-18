"""Event effects may branch on the rarity of a chosen master-deck card."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardRarity, Effect, EffectType,
                           EventDefinition, EventOptionDefinition, RoomKind,
                           Target, choose_event_option, enter_room, new_run,
                           start_event)


EVENT = EventDefinition("rarity", (EventOptionDefinition("offer", (
    Effect(EffectType.HEAL, 3, Target.SELF,
           required_selected_card_rarity=CardRarity.UNCOMMON),
    Effect(EffectType.REMOVE_MASTER_DECK_CARDS, 1, Target.SELF),
    Effect(EffectType.LOSE_HP, 1, Target.SELF,
           required_selected_card_rarity=CardRarity.CURSE),
)),))


def _start(card):
    return start_event(enter_room(new_run(
        (card.key,), {card.key: card}, player_hp=5, player_max_hp=10,
        player_block=4), RoomKind.EVENT), EVENT)


def test_conditional_heal_precedes_removal_effect():
    card = CardDefinition("uncommon", 0, (), rarity=CardRarity.UNCOMMON,
                          on_master_deck_remove_effects=(
                              Effect(EffectType.LOSE_HP, 2, Target.SELF),))
    result = choose_event_option(_start(card), "offer")
    assert result.player_hp == 6
    assert result.deck == ()


def test_conditional_curse_loss_follows_removal_and_bypasses_block():
    card = CardDefinition("curse", 0, (), rarity=CardRarity.CURSE)
    result = choose_event_option(_start(card), "offer")
    assert result.deck == ()
    assert result.player_hp == 4 and result.player_block == 4


def test_empty_purgeable_pool_skips_rarity_outcomes():
    card = CardDefinition("fixed", 0, (), rarity=CardRarity.RARE,
                          purgeable=False)
    result = choose_event_option(_start(card), "offer")
    assert result.deck == (card.key,)
    assert result.player_hp == 5


def test_rarity_outcome_uses_the_only_removable_copy_when_another_is_bottled():
    protected = CardDefinition("protected-curse", 0, (), rarity=CardRarity.CURSE)
    eligible = CardDefinition("free-uncommon", 0, (), rarity=CardRarity.UNCOMMON)
    deck = (protected.key, eligible.key)
    cards = {card.key: card for card in (protected, eligible)}
    run = new_run(deck, cards, player_hp=5, player_max_hp=10,
                  bottled_deck_indices=frozenset({0}))
    state = start_event(enter_room(run, RoomKind.EVENT), EVENT)

    with pytest.raises(ValueError, match="purgeable"):
        choose_event_option(state, "offer", remove_card_indices=(0,))
    result = choose_event_option(state, "offer")
    assert result.deck == (protected.key,)
    assert result.bottled_deck_indices == frozenset({0})
    assert result.player_hp == 8


def test_encoder_preserves_rarity_condition_on_existing_effect_token():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.HEAL
               and token.card_rarity == CardRarity.UNCOMMON for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.card_rarity == CardRarity.CURSE for token in tokens)
    with pytest.raises(ValueError, match="selected-card rarity"):
        Effect(EffectType.HEAL, 1, Target.SELF,
               required_selected_card_rarity=3)
    with pytest.raises(ValueError, match="valid options"):
        EventDefinition("bad", (EventOptionDefinition("heal", (
            Effect(EffectType.HEAL, 1, Target.SELF,
                   required_selected_card_rarity=CardRarity.RARE),
        )),))
