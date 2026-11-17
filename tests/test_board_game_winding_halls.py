"""Winding Halls source outcomes reuse reward, Curse, and HP transitions."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, RoomKind,
                           available_event_options, choose_event_option,
                           enter_room, new_run, start_event)
from spire_rl.game.content.board_game.cards import ANGER, BACKFLIP, INJURY
from spire_rl.game.content.board_game.events import EVENTS, WINDING_HALLS


def _started(*, hp=5):
    return start_event(enter_room(new_run(
        (), {}, player_hp=hp, player_max_hp=10,
        normal_reward_deck=(ANGER.key, BACKFLIP.key),
        reward_card_catalog={ANGER.key: ANGER, BACKFLIP.key: BACKFLIP},
        curse_deck=(INJURY.key,)), RoomKind.EVENT), WINDING_HALLS)


def test_embrace_madness_obtains_two_physical_reward_cards_without_hp_loss():
    started = _started()
    assert available_event_options(started) == ("embrace_madness", "writhe", "hp")
    result = choose_event_option(started, "embrace_madness")
    assert result.deck == (ANGER.key, BACKFLIP.key)
    assert result.normal_reward_deck == ()
    assert result.player_hp == 5


def test_writhe_heals_three_and_gains_one_curse():
    result = choose_event_option(_started(), "writhe")
    assert result.player_hp == 8
    assert result.deck == (INJURY.key,)
    assert result.curse_deck == ()
    capped = choose_event_option(_started(hp=9), "writhe")
    assert capped.player_hp == 10 and capped.deck == (INJURY.key,)


def test_hp_choice_loses_two_without_other_rewards():
    result = choose_event_option(_started(), "hp")
    assert result.player_hp == 3
    assert result.deck == ()


def test_winding_halls_registry_and_mechanics_encoding():
    assert EVENTS[WINDING_HALLS.key] is WINDING_HALLS
    tokens = mechanic_tokens(WINDING_HALLS)
    assert sum(token.kind == 190 for token in tokens) == 3
    assert any(token.effect_type == EffectType.GAIN_RANDOM_NORMAL_CARDS
               and token.resource == Resource.NORMAL_REWARD_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.resource == Resource.PLAYER_HP
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP
               for token in tokens)
