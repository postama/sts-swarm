"""A cross-character event draws from the chosen physical color pool."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RoomKind, Target,
                           available_event_options, claim_event_card_choice,
                           choose_event_option, enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP, BLADE_DANCE


_OFFER = Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3, Target.SELF,
                reward_character=BoardGameClass.SILENT)
_EVENT = EventDefinition("foreign", (
    EventOptionDefinition("silent", (_OFFER,),
                          excluded_character=BoardGameClass.SILENT),))


def test_foreign_preview_rotates_only_foreign_pool_and_claim_keeps_source_copy():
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
    assert preview.normal_reward_deck == (ANGER.key,)
    assert preview.other_normal_reward_decks[BoardGameClass.SILENT] == normal
    claimed = claim_event_card_choice(preview, 0)
    assert claimed.deck == (BACKFLIP.key,)
    # The pinned mod's removeCardFromRewardDeck still addresses the player's
    # own pool, so claiming a foreign card leaves the foreign copy intact.
    assert claimed.other_normal_reward_decks[BoardGameClass.SILENT] == normal
    assert claimed.normal_reward_deck == (ANGER.key,)


def test_character_exclusion_and_color_have_distinct_model_inputs():
    silent = start_event(enter_room(new_run(
        (), {}, player_hp=10, character=BoardGameClass.SILENT), RoomKind.EVENT), _EVENT)
    assert available_event_options(silent) == ()
    with pytest.raises(ValueError, match="excludes this character"):
        choose_event_option(silent, "silent")
    tokens = mechanic_tokens(_EVENT)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_CHOICE
               and token.reward_character == BoardGameClass.SILENT for token in tokens)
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
