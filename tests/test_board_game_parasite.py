"""Parasite is unplayable and costs two run HP per removed copy."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, Resource, Trigger, new_run,
                           remove_deck_card)
from spire_rl.game.content.board_game.cards import CARDS, PARASITE


def test_parasite_removal_loses_two_hp_for_each_copy():
    assert CARDS[PARASITE.key] is PARASITE
    assert PARASITE.kind == CardKind.CURSE
    assert not PARASITE.playable
    state = new_run((PARASITE.key, PARASITE.key), CARDS, player_hp=5)
    first = remove_deck_card(state, 0)
    second = remove_deck_card(first, 0)
    assert (state.player_hp, first.player_hp, second.player_hp) == (5, 3, 1)
    assert (state.player_max_hp, first.player_max_hp, second.player_max_hp) == (5, 5, 5)
    assert second.deck == ()


def test_parasite_hp_loss_is_clamped_and_encoded():
    state = new_run((PARASITE.key,), CARDS, player_hp=1)
    assert remove_deck_card(state, 0).player_hp == 0
    tokens = mechanic_tokens(PARASITE)
    assert any(token.trigger == Trigger.MASTER_DECK_CARD_REMOVED
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
