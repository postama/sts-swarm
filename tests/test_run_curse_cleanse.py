"""A run cleanse removes each eligible Curse and resolves deck-loss effects."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import (ASCENDERS_BANE, INJURY,
                                                     PARASITE, STRIKE_RED)


CLEANSE = Effect(EffectType.REMOVE_ALL_MASTER_DECK_CURSES, 0, Target.SELF)
EVENT = EventDefinition("cleanse", (EventOptionDefinition("cleanse", (CLEANSE,)),))


def test_cleanse_removes_every_eligible_copy_and_resolves_parasite_loss():
    deck = (PARASITE.key, ASCENDERS_BANE.key, INJURY.key,
            STRIKE_RED.key, PARASITE.key)
    cards = {card.key: card for card in
             (PARASITE, ASCENDERS_BANE, INJURY, STRIKE_RED)}
    state = start_event(enter_room(new_run(deck, cards, player_hp=10),
                                   RoomKind.EVENT), EVENT)
    chosen = choose_event_option(state, "cleanse")
    assert chosen.deck == (ASCENDERS_BANE.key, STRIKE_RED.key)
    assert chosen.player_hp == 6
    assert state.deck == deck and state.player_hp == 10


def test_cleanse_is_available_for_empty_deck_and_has_typed_encoder_token():
    state = start_event(enter_room(new_run((), {}, player_hp=10),
                                   RoomKind.EVENT), EVENT)
    assert choose_event_option(state, "cleanse").deck == ()
    assert any(token.effect_type == EffectType.REMOVE_ALL_MASTER_DECK_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind == CardKind.CURSE
               for token in mechanic_tokens(EVENT))


def test_cleanse_rejects_count_and_enemy_target():
    with pytest.raises(ValueError, match="Curse cleanse"):
        Effect(EffectType.REMOVE_ALL_MASTER_DECK_CURSES, 1, Target.SELF)
    with pytest.raises(ValueError, match="Curse cleanse"):
        Effect(EffectType.REMOVE_ALL_MASTER_DECK_CURSES, 0, Target.ENEMY)
