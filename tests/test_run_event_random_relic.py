"""A random event relic is revealed before choices and later event effects."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, Resource, RoomKind, Target,
                           claim_event_relic, choose_event_option, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.cards import (BACKFLIP, DEFEND_RED,
                                                     INJURY, STRIKE_RED)
from spire_rl.game.content.board_game.relics import EMPTY_CAGE, OLD_COIN


EVENT = EventDefinition("random relic", (
    EventOptionDefinition("take", (
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
))


def _started(relic):
    cards = {card.key: card for card in (STRIKE_RED, DEFEND_RED, BACKFLIP)}
    return start_event(enter_room(new_run(
        (STRIKE_RED.key, DEFEND_RED.key, BACKFLIP.key), cards,
        player_hp=10, relic_deck=(relic.key,),
        relic_catalog={relic.key: relic}, curse_deck=(INJURY.key,)),
        RoomKind.EVENT), EVENT)


def test_relic_equip_precedes_curse_followup_and_blocks_room_advance():
    started = _started(OLD_COIN)
    revealed = choose_event_option(started, "take")
    assert revealed.pending_event_relic_key == OLD_COIN.key
    assert revealed.deck == started.deck and revealed.gold == 0
    assert revealed.curse_deck == (INJURY.key,)
    with pytest.raises(ValueError, match="event relic"):
        enter_room(revealed, RoomKind.COMBAT)
    claimed = claim_event_relic(revealed)
    assert claimed.relics == (OLD_COIN,)
    assert claimed.gold == 10
    assert claimed.deck[-1] == INJURY.key
    assert claimed.curse_deck == ()
    assert claimed.pending_event_relic_key is None


def test_revealed_relic_can_request_its_own_equip_card_choices():
    revealed = choose_event_option(_started(EMPTY_CAGE), "take")
    with pytest.raises(ValueError, match="choose the required number"):
        claim_event_relic(revealed)
    claimed = claim_event_relic(revealed, remove_card_indices=(0, 2))
    assert claimed.deck == (DEFEND_RED.key, INJURY.key)
    assert claimed.relics == ()
    assert claimed.curse_deck == ()


def test_random_relic_gain_has_owned_relic_encoding_and_validation():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC
               and token.resource == Resource.OWNED_RELICS
               for token in tokens)
    renamed = EventDefinition("renamed", (EventOptionDefinition(
        "other", EVENT.options[0].effects),))
    assert mechanic_tokens(renamed) == tokens
    with pytest.raises(ValueError, match="random relic gain"):
        Effect(EffectType.GAIN_RANDOM_RELIC, 2, Target.SELF)
    with pytest.raises(ValueError, match="random relic gain"):
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.ENEMY)
