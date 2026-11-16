"""Note for Yourself previews another color and grants Defect's Shard."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, RoomKind, available_event_options,
                           claim_event_card_choice, choose_event_option,
                           enter_room, new_run, skip_event_card_choice,
                           start_event)
from spire_rl.game.content.board_game.cards import BALL_LIGHTNING, CLAW, SEEK
from spire_rl.game.content.board_game.events import EVENTS, NOTE_FOR_YOURSELF
from spire_rl.game.content.board_game.relics import PRISMATIC_SHARD


@pytest.mark.parametrize("character", list(BoardGameClass))
def test_only_other_character_colors_are_offered(character):
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, character=character), RoomKind.EVENT), NOTE_FOR_YOURSELF)
    assert available_event_options(state) == ("continue",)
    state = choose_event_option(state, "continue")
    assert set(available_event_options(state)) == {
        color.name.lower() for color in BoardGameClass if color != character}
    with pytest.raises(ValueError, match="excludes this character"):
        choose_event_option(state, character.name.lower())


def test_defect_choice_grants_shard_and_uses_foreign_golden_ticket_pool():
    foreign = ("BGGoldenTicket_B", BALL_LIGHTNING.key, CLAW.key)
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    orb_slots=0,
                    other_normal_reward_decks={BoardGameClass.DEFECT: foreign},
                    other_rare_reward_decks={BoardGameClass.DEFECT: (SEEK.key,)})
    own = state.normal_reward_deck
    state = start_event(enter_room(state, RoomKind.EVENT), NOTE_FOR_YOURSELF)
    state = choose_event_option(state, "continue")
    preview = choose_event_option(state, "defect")
    assert preview.event_resolved
    assert PRISMATIC_SHARD in preview.relics
    assert preview.orb_slots == 2
    assert preview.pending_event_card_options == (SEEK.key, BALL_LIGHTNING.key, CLAW.key)
    assert preview.normal_reward_deck == own
    assert preview.other_normal_reward_decks[BoardGameClass.DEFECT] == foreign
    claimed = claim_event_card_choice(preview, 0)
    assert claimed.deck == (SEEK.key,)
    assert claimed.other_rare_reward_decks[BoardGameClass.DEFECT] == ()
    assert claimed.pending_event_card_options == ()


def test_foreign_card_reward_can_be_declined_without_spending_its_copies():
    foreign = ("BGGoldenTicket_B", BALL_LIGHTNING.key, CLAW.key)
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    other_normal_reward_decks={BoardGameClass.DEFECT: foreign},
                    other_rare_reward_decks={BoardGameClass.DEFECT: (SEEK.key,)})
    state = start_event(enter_room(state, RoomKind.EVENT), NOTE_FOR_YOURSELF)
    preview = choose_event_option(choose_event_option(state, "continue"),
                                  "defect")
    skipped = skip_event_card_choice(preview)
    assert skipped.deck == ()
    assert skipped.pending_event_card_options == ()
    assert skipped.other_normal_reward_decks[BoardGameClass.DEFECT] == foreign
    assert skipped.other_rare_reward_decks[BoardGameClass.DEFECT] == (SEEK.key,)
    assert PRISMATIC_SHARD in skipped.relics


def test_note_is_registered_and_color_mechanics_are_encoded():
    assert EVENTS[NOTE_FOR_YOURSELF.key] is NOTE_FOR_YOURSELF
    tokens = mechanic_tokens(NOTE_FOR_YOURSELF)
    assert {token.reward_character for token in tokens if token.kind == 229} == {
        *BoardGameClass}
    assert any(token.reward_character == BoardGameClass.DEFECT and token.effect_type
               for token in tokens)
