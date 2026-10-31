"""Empty Cage removes two chosen cards immediately and is then discarded."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, Trigger, equip_relic, new_run)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED, PARASITE, STRIKE_RED
from spire_rl.game.content.board_game.relics import EMPTY_CAGE, RELICS


def test_empty_cage_removes_two_cards_and_resolves_parasite_loss():
    state = new_run((STRIKE_RED.key, DEFEND_RED.key, PARASITE.key), CARDS,
                    player_hp=5)
    result = equip_relic(state, EMPTY_CAGE, remove_card_indices=(0, 2))
    assert result.deck == (DEFEND_RED.key,)
    assert result.player_hp == 3
    assert result.relics == ()
    assert state.deck == (STRIKE_RED.key, DEFEND_RED.key, PARASITE.key)


def test_empty_cage_auto_removes_fewer_than_two_cards():
    state = new_run((STRIKE_RED.key,), CARDS, player_hp=10)
    assert equip_relic(state, EMPTY_CAGE).deck == ()


def test_empty_cage_with_no_purgeable_cards_is_consumed():
    state = new_run((), CARDS, player_hp=10)
    result = equip_relic(state, EMPTY_CAGE)
    assert result.deck == ()
    assert result.relics == ()
    assert result.player_hp == 10


def test_empty_cage_model_input_has_removal_and_consumption():
    assert RELICS[EMPTY_CAGE.key] is EMPTY_CAGE
    tokens = mechanic_tokens(EMPTY_CAGE)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.REMOVE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount > 0 for token in tokens)
    assert any(token.kind == 152 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
