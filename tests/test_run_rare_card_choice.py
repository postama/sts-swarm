"""Run-level rare-card preview choices and physical copy removal."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect, begin_combat, claim_rare_card_choice,
                           equip_relic, new_run, skip_rare_card_choice)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import MOLTEN_EGG


RARE_OFFER = RelicDefinition("test rare offer", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 5, Target.SELF),
    )),
), consumed_on_equip=True)


def test_rare_offer_draws_five_then_claims_one_physical_card():
    deck = ("BGFeed", "BGOffering", "BGImpervious", "BGBarricade",
            "BGJuggernaut", "BGExhume")
    run = new_run((), {}, player_hp=10, rare_reward_deck=deck)
    offered = equip_relic(run, RARE_OFFER)
    assert offered.pending_rare_card_options == deck[:5]
    assert offered.rare_reward_deck == ("BGExhume",) + deck[:5]
    assert RARE_OFFER not in offered.relics
    with pytest.raises(ValueError, match="resolve rare card choice"):
        begin_combat(offered, EnemyDefinition("dummy", 5, 0))
    claimed = claim_rare_card_choice(offered, 1)
    assert claimed.deck == ("BGOffering",)
    assert claimed.cards["BGOffering"] is CARDS["BGOffering"]
    assert claimed.pending_rare_card_options == ()
    assert claimed.rare_reward_deck == ("BGExhume", "BGFeed", "BGImpervious",
                                        "BGBarricade", "BGJuggernaut")
    assert run.deck == ()


def test_relic_rare_offer_can_be_skipped_without_consuming_cards_or_egg():
    run = new_run((), {}, player_hp=10, relics=(MOLTEN_EGG,),
                  rare_reward_deck=("BGFeed", "BGImpervious"))
    offered = equip_relic(run, RARE_OFFER)
    skipped = skip_rare_card_choice(offered)
    assert skipped.deck == ()
    assert skipped.pending_rare_card_options == ()
    assert skipped.pending_rare_card_preview_keys == ()
    assert skipped.rare_reward_deck == offered.rare_reward_deck
    assert skipped.relic_charges == offered.relic_charges
    assert begin_combat(skipped, EnemyDefinition("dummy", 5, 0))
    with pytest.raises(ValueError, match="no rare card choice"):
        skip_rare_card_choice(skipped)


def test_corpse_explosion_can_be_claimed_from_rare_offer():
    run = new_run((), {}, player_hp=10,
                  rare_reward_deck=("BGCorpseExplosion", "BGFeed"))
    offered = equip_relic(run, RARE_OFFER)
    assert offered.pending_rare_card_options == ("BGCorpseExplosion", "BGFeed")
    claimed = claim_rare_card_choice(offered, 0)
    assert claimed.deck == ("BGCorpseExplosion",)
    assert claimed.cards["BGCorpseExplosion"] is CARDS["BGCorpseExplosion"]
    assert offered.pending_rare_card_options[0] == "BGCorpseExplosion"
    assert claim_rare_card_choice(offered, 1).deck == ("BGFeed",)


def test_rare_attack_preview_uses_egg_upgrade_without_spending_until_claim():
    run = new_run((), {}, player_hp=10, relics=(MOLTEN_EGG,),
                  rare_reward_deck=("BGFeed", "BGImpervious"))
    offered = equip_relic(run, RARE_OFFER)
    assert offered.pending_rare_card_options == ("BGFeed", "BGImpervious")
    assert offered.pending_rare_card_preview_keys == ("BGFeed+", "BGImpervious")
    assert offered.relic_charges == (3,)
    claimed = claim_rare_card_choice(offered, 0)
    assert claimed.deck == ("BGFeed+",)
    assert claimed.rare_reward_deck == ("BGImpervious",)
    assert claimed.relic_charges == (2,)
    assert claimed.pending_rare_card_preview_keys == ()


def test_rare_offer_encoder_exposes_pool_and_master_deck():
    resources = {token.resource for token in mechanic_tokens(RARE_OFFER)
                 if token.effect_type == EffectType.OFFER_RARE_CARD_CHOICE}
    assert resources == {Resource.RARE_REWARD_CARDS, Resource.MASTER_DECK_CARDS}
    with pytest.raises(ValueError, match="rare card offer"):
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 0, Target.SELF)
