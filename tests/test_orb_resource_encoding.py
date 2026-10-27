"""Orb collection effects keep a shared typed resource across entities."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, RelicDefinition,
                           Resource, Target, Trigger, TriggeredEffect)
from spire_rl.game.content.board_game.orbs import LIGHTNING


CHANNEL = Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING)


def test_channel_orb_names_orbs_in_play_for_card_and_relic():
    card = CardDefinition("channel-card", 1, (CHANNEL,))
    relic = RelicDefinition("channel-relic", (
        TriggeredEffect(Trigger.PRE_BATTLE, 1.0, (CHANNEL,)),
    ))
    for entity in (card, relic):
        assert any(token.effect_type == EffectType.CHANNEL_ORB
                   and token.resource == Resource.ORBS_IN_PLAY
                   and token.amount == math.log1p(1)
                   for token in mechanic_tokens(entity))


def test_orb_removal_and_evocation_use_the_same_collection_resource():
    effects = (
        Effect(EffectType.EVOKE_ORB, 1, Target.CHOSEN_ORB),
        Effect(EffectType.RECURSE_ORB, 1, Target.CHOSEN_ORB),
        Effect(EffectType.REMOVE_ALL_ORBS, 0, Target.SELF),
        Effect(EffectType.EVOKE_ALL_ORBS, 0, Target.SELF),
    )
    card = CardDefinition("orb-collection-card", 1, effects)
    tokens = mechanic_tokens(card)
    for effect in effects:
        assert any(token.effect_type == effect.type
                   and token.resource == Resource.ORBS_IN_PLAY
                   for token in tokens)
