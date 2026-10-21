"""A cross-character event draws from the chosen physical color pool."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           available_event_options, claim_event_card_choice,
                           choose_event_option, enter_room, new_run,
                           skip_event_card_choice, start_event)
from spire_rl.game.content.board_game.cards import (ADRENALINE, ANGER,
                                                     BACKFLIP, BLADE_DANCE)
from spire_rl.game.normal_reward_deck import golden_ticket_key


_OFFER = Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3, Target.SELF,
                reward_character=BoardGameClass.SILENT)
_EVENT = EventDefinition("foreign", (
    EventOptionDefinition("silent", (_OFFER,),
                          excluded_character=BoardGameClass.SILENT),))


def test_foreign_preview_rotates_only_foreign_pool_and_claim_removes_source_copy():
    normal = (BACKFLIP.key, BLADE_DANCE.key, BACKFLIP.key)
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    normal_reward_deck=(ANGER.key,),
                    rare_reward_deck=(ANGER.key,),
                    other_normal_reward_decks={BoardGameClass.SILENT: normal},
                    other_rare_reward_decks={BoardGameClass.SILENT: (BLADE_DANCE.key,)},
                    reward_card_catalog={card.key: card for card in
                                         (ANGER, BACKFLIP, BLADE_DANCE)})
    event = start_event(enter_room(state, RoomKind.EVENT), _EVENT)
    assert available_event_options(event) == ("silent",)
    preview = choose_event_option(event, "silent")
    assert preview.pending_event_card_options == (BACKFLIP.key, BLADE_DANCE.key)
    assert preview.pending_event_card_reward_character == BoardGameClass.SILENT
    assert preview.normal_reward_deck == (ANGER.key,)
    assert preview.other_normal_reward_decks[BoardGameClass.SILENT] == normal
    claimed = claim_event_card_choice(preview, 0)
    assert claimed.deck == (BACKFLIP.key,)
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == (
        BLADE_DANCE.key, BACKFLIP.key)
    assert claimed.normal_reward_deck == (ANGER.key,)
    assert claimed.pending_event_card_reward_character is None


def test_foreign_golden_ticket_claim_removes_rare_source_copy_only():
    ticket = golden_ticket_key(BoardGameClass.SILENT)
    normal = (ticket, BACKFLIP.key, BLADE_DANCE.key)
    rare = (ADRENALINE.key,)
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    normal_reward_deck=(ANGER.key,),
                    other_normal_reward_decks={BoardGameClass.SILENT: normal},
                    other_rare_reward_decks={BoardGameClass.SILENT: rare},
                    reward_card_catalog={card.key: card for card in
                                         (ANGER, ADRENALINE, BACKFLIP, BLADE_DANCE)})
    preview = choose_event_option(start_event(
        enter_room(state, RoomKind.EVENT), _EVENT), "silent")
    assert preview.pending_event_card_options == (
        ADRENALINE.key, BACKFLIP.key, BLADE_DANCE.key)
    claimed = claim_event_card_choice(preview, 0)
    assert claimed.deck == (ADRENALINE.key,)
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == normal
    assert claimed.other_rare_reward_decks[BoardGameClass.SILENT] == ()
    assert claimed.normal_reward_deck == (ANGER.key,)


def test_skipping_foreign_choice_preserves_source_copies_and_clears_source():
    normal = (BACKFLIP.key, BLADE_DANCE.key, BACKFLIP.key)
    state = new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                    other_normal_reward_decks={BoardGameClass.SILENT: normal},
                    other_rare_reward_decks={BoardGameClass.SILENT: (ADRENALINE.key,)},
                    reward_card_catalog={card.key: card for card in
                                         (BACKFLIP, BLADE_DANCE, ADRENALINE)})
    preview = choose_event_option(start_event(
        enter_room(state, RoomKind.EVENT), _EVENT), "silent")
    skipped = skip_event_card_choice(preview)
    assert skipped.other_normal_reward_decks[BoardGameClass.SILENT] == normal
    assert skipped.other_rare_reward_decks[BoardGameClass.SILENT] == (ADRENALINE.key,)
    assert skipped.pending_event_card_reward_character is None


def test_character_exclusion_and_color_have_distinct_model_inputs():
    silent = start_event(enter_room(new_run(
        (), {}, player_hp=10, character=BoardGameClass.SILENT), RoomKind.EVENT), _EVENT)
    assert available_event_options(silent) == ()
    with pytest.raises(ValueError, match="excludes this character"):
        choose_event_option(silent, "silent")
    tokens = mechanic_tokens(_EVENT)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_CHOICE
               and token.reward_character == BoardGameClass.SILENT
               and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert any(token.kind == 229 and token.reward_character == BoardGameClass.SILENT
               for token in tokens)
    assert SemanticEntityEncoder()(_EVENT).shape == (64,)
    other = Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3, Target.SELF,
                   reward_character=BoardGameClass.DEFECT)
    assert mechanic_tokens(EventDefinition("foreign", (
        EventOptionDefinition("defect", (other,)),))) != tokens


def test_foreign_reward_fields_validate():
    with pytest.raises(ValueError, match="reward character"):
        Effect(EffectType.GAIN_GOLD, 1, Target.SELF,
               reward_character=BoardGameClass.SILENT)
    with pytest.raises(ValueError, match="event option"):
        EventOptionDefinition("wrong", excluded_character=99)
