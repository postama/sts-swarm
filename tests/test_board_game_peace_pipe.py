"""Peace Pipe may remove a card after Rest; removal keeps its own effects."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind, Trigger, enter_room,
                           new_run, rest_at_campfire)
from spire_rl.game.content.board_game.cards import CARDS, PARASITE
from spire_rl.game.content.board_game.relics import PEACE_PIPE, RELICS


def test_peace_pipe_offers_optional_rest_removal():
    state = enter_room(new_run((PARASITE.key,), CARDS, player_hp=1,
                               player_max_hp=10, relics=(PEACE_PIPE,)),
                       RoomKind.CAMPFIRE)
    skipped = rest_at_campfire(state)
    removed = rest_at_campfire(state, remove_card_index=0)
    assert (skipped.player_hp, skipped.deck) == (4, (PARASITE.key,))
    assert (removed.player_hp, removed.deck) == (2, ())
    assert (state.player_hp, state.deck) == (1, (PARASITE.key,))


def test_peace_pipe_rest_works_with_no_card_to_remove():
    state = enter_room(new_run((), CARDS, player_hp=5,
                               player_max_hp=10, relics=(PEACE_PIPE,)),
                       RoomKind.CAMPFIRE)
    rested = rest_at_campfire(state)
    assert rested.player_hp == 8
    assert rested.deck == ()
    assert rested.campfire_action_used


def test_peace_pipe_model_input_exposes_rest_and_optional_removal():
    assert RELICS[PEACE_PIPE.key] is PEACE_PIPE
    tokens = mechanic_tokens(PEACE_PIPE)
    assert any(token.trigger == Trigger.CAMPFIRE_REST for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_MASTER_DECK_CARD_REMOVAL
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount > 0 for token in tokens)
