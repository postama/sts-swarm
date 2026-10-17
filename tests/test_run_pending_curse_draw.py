"""A drawn Curse can wait through relic equip before entering the deck."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EventDefinition,
                           EventOptionDefinition, RelicDefinition, Resource,
                           RoomKind, Target, Trigger, TriggeredEffect,
                           claim_event_relic, claim_pending_curse,
                           choose_event_option, enter_room,
                           new_run, start_event)
from spire_rl.game.content.board_game.cards import INJURY, PARASITE


RELIC = RelicDefinition("draws another Curse", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
    )),
))
DRAW = Effect(EffectType.DRAW_ROTATING_CURSE, 1, Target.SELF)
OBTAIN = Effect(EffectType.OBTAIN_PENDING_CURSE, 1, Target.SELF)
EVENT = EventDefinition("draw before equip", (
    EventOptionDefinition("take", (
        DRAW,
        Effect(EffectType.GAIN_RANDOM_RELIC, 1, Target.SELF),
        OBTAIN,
    )),
))


def test_draw_rotates_before_relic_equip_but_obtains_afterward():
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, curse_deck=(INJURY.key, PARASITE.key),
        relic_deck=(RELIC.key,), relic_catalog={RELIC.key: RELIC}),
        RoomKind.EVENT), EVENT)
    revealed = choose_event_option(state, "take")
    assert revealed.pending_drawn_curse_key == INJURY.key
    assert revealed.curse_deck == (PARASITE.key, INJURY.key)
    assert revealed.deck == ()
    with pytest.raises(ValueError, match="event relic"):
        claim_pending_curse(revealed)
    claimed = claim_event_relic(revealed)
    assert claimed.deck == (PARASITE.key, INJURY.key)
    assert claimed.curse_deck == (INJURY.key,)
    assert claimed.pending_drawn_curse_key is None


def test_pending_curse_steps_have_distinct_pool_and_deck_inputs():
    tokens = mechanic_tokens(EVENT)
    assert any(token.effect_type == EffectType.DRAW_ROTATING_CURSE
               and token.resource == Resource.CURSE_REWARD_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.OBTAIN_PENDING_CURSE
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    with pytest.raises(ValueError, match="pending Curse steps"):
        Effect(EffectType.DRAW_ROTATING_CURSE, 0, Target.SELF)
    with pytest.raises(ValueError, match="pending Curse steps"):
        Effect(EffectType.OBTAIN_PENDING_CURSE, 1, Target.ENEMY)
