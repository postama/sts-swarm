"""Pandora's Box transforms three chosen non-Curses on acquisition."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource, Trigger,
                           equip_relic, new_run)
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_RED,
                                                     PARASITE, STRIKE_RED)
from spire_rl.game.content.board_game.relics import PANDORAS_BOX, RELICS


def test_pandoras_box_transforms_three_chosen_physical_cards_and_is_discarded():
    run = new_run((STRIKE_RED.key, PARASITE.key, DEFEND_RED.key,
                   STRIKE_RED.key, DEFEND_RED.key),
                  CARDS, player_hp=10, character=BoardGameClass.IRONCLAD,
                  normal_reward_deck=("BGCleave", "BGAnger", "BGFlex"))
    transformed = equip_relic(run, PANDORAS_BOX,
                              transform_card_indices=(0, 2, 4))
    assert transformed.deck == (PARASITE.key, STRIKE_RED.key,
                                "BGCleave", "BGAnger", "BGFlex")
    assert transformed.normal_reward_deck == ()
    assert PANDORAS_BOX not in transformed.relics
    assert run.deck[0] == STRIKE_RED.key


def test_pandoras_box_with_no_transformable_cards_consumes_without_drawing():
    run = new_run((PARASITE.key,), CARDS, player_hp=10,
                  normal_reward_deck=("BGCleave",))
    transformed = equip_relic(run, PANDORAS_BOX)
    assert transformed.deck == (PARASITE.key,)
    assert transformed.normal_reward_deck == run.normal_reward_deck
    assert transformed.relics == ()


def test_pandoras_box_auto_transforms_all_when_three_or_fewer_are_eligible():
    run = new_run((STRIKE_RED.key, PARASITE.key, DEFEND_RED.key),
                  CARDS, player_hp=10, character=BoardGameClass.IRONCLAD,
                  normal_reward_deck=("BGCleave", "BGAnger"))
    transformed = equip_relic(run, PANDORAS_BOX)
    assert transformed.deck == (PARASITE.key, "BGCleave", "BGAnger")
    assert transformed.normal_reward_deck == ()
    assert PANDORAS_BOX not in transformed.relics


def test_pandoras_box_registered_and_encodes_both_decks():
    assert RELICS[PANDORAS_BOX.key] is PANDORAS_BOX
    assert PANDORAS_BOX.triggered_effects[0].trigger == Trigger.EQUIP
    effects = PANDORAS_BOX.triggered_effects[0].effects
    assert effects[0].amount == 3
    resources = {token.resource for token in mechanic_tokens(PANDORAS_BOX)
                 if token.effect_type == EffectType.TRANSFORM_MASTER_DECK_CARDS}
    assert resources == {Resource.MASTER_DECK_CARDS, Resource.NORMAL_REWARD_CARDS}
