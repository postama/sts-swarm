"""Rare offers can require choosing a card rather than permit a skip."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, RelicDefinition, Resource,
                           Target, Trigger, TriggeredEffect,
                           claim_rare_card_choice, equip_relic, new_run,
                           skip_rare_card_choice)


MANDATORY_RELIC = RelicDefinition("mandatory-rare-offer-fixture", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 2, Target.SELF,
               must_choose=True),
    )),
), consumed_on_equip=True)


def test_mandatory_rare_offer_requires_claim_and_encodes_requirement():
    run = new_run((), {}, player_hp=10,
                  rare_reward_deck=("BGFeed", "BGOffering"))
    offered = equip_relic(run, MANDATORY_RELIC)
    assert offered.pending_rare_card_must_choose
    with pytest.raises(ValueError, match="requires a choice"):
        skip_rare_card_choice(offered)
    claimed = claim_rare_card_choice(offered, 0)
    assert claimed.deck == ("BGFeed",)
    assert not claimed.pending_rare_card_must_choose
    assert any(token.kind == 310
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in mechanic_tokens(MANDATORY_RELIC))


def test_mandatory_choice_requires_rare_offer_effect():
    with pytest.raises(ValueError, match="mandatory choice"):
        Effect(EffectType.GAIN_GOLD, 1, Target.SELF, must_choose=True)
