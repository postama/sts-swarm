"""Shared combat offer steps used by The Courier."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BuyPurchaseOffer, ChooseCourierDeck,
                           DiscardPendingPotion, DiscardPurchaseOffer, Effect,
                           EffectType, EnemyDefinition, RelicDefinition, Resource,
                           Target, UseRelic, begin_combat, finish_combat,
                           legal_actions, new_run, step)
from spire_rl.game.content.board_game.potions import WEAK_POTION
from spire_rl.game.content.board_game.relics import (ANCHOR, DISCARDED_OLD_COIN,
                                                      LOADED_DIE, SOZU,
                                                      TOOLBOX)


SOURCE = RelicDefinition("test Courier source", (), active_effects=(
    Effect(EffectType.OFFER_COURIER_PURCHASE, 1, Target.SELF),
), active_uses_per_combat=1)


def _combat(*, gold: int = 8, relics=(SOURCE,),
            relic_deck=(ANCHOR.key,), potion_deck=("BGWeak Potion",)):
    run = new_run((), {}, player_hp=10, gold=gold, relics=relics,
                  relic_deck=relic_deck, potion_deck=potion_deck)
    return run, begin_combat(run, EnemyDefinition("dummy", 5, 0))


def test_potion_offer_buy_and_discard_use_physical_deck_and_gold():
    _, combat = _combat()
    choosing = step(combat, UseRelic(0))
    assert set(legal_actions(choosing)) == {ChooseCourierDeck("potion"),
                                            ChooseCourierDeck("relic")}
    offered = step(choosing, ChooseCourierDeck("potion"))
    assert offered.pending_purchase_offer.key == WEAK_POTION.key
    assert offered.pending_purchase_offer.price == 2
    assert offered.potion_deck == ("BGWeak Potion",)
    bought = step(offered, BuyPurchaseOffer())
    assert bought.player_gold == 6
    assert bought.potions == [WEAK_POTION]
    assert bought.pending_purchase_offer is None
    assert UseRelic(0) not in legal_actions(bought)
    discarded = step(offered, DiscardPurchaseOffer())
    assert discarded.player_gold == 8
    assert discarded.potions == []


def test_old_coin_draw_grants_marker_redraws_then_purchase_persists():
    run, combat = _combat(relic_deck=("BGOld Coin", ANCHOR.key))
    offered = step(step(combat, UseRelic(0)), ChooseCourierDeck("relic"))
    assert offered.relic_deck == ("BGOld Coin", ANCHOR.key)
    assert offered.relics == (SOURCE, DISCARDED_OLD_COIN)
    assert offered.pending_purchase_offer.key == ANCHOR.key
    assert offered.pending_purchase_offer.price == 6
    bought = step(offered, BuyPurchaseOffer())
    assert bought.player_gold == 2
    assert bought.relics == (SOURCE, DISCARDED_OLD_COIN, ANCHOR)
    assert bought.relic_deck == ("BGOld Coin",)
    bought.enemy_hp = 0
    finished = finish_combat(run, bought)
    assert finished.relics == (SOURCE, DISCARDED_OLD_COIN, ANCHOR)
    assert finished.gold == 2
    assert finished.relic_deck == ("BGOld Coin",)


def test_purchase_choice_respects_sozu_insufficient_gold_and_full_inventory():
    _, combat = _combat(gold=0, relics=(SOURCE, SOZU))
    choosing = step(combat, UseRelic(0))
    assert legal_actions(choosing) == (ChooseCourierDeck("relic"),)
    offered = step(choosing, ChooseCourierDeck("relic"))
    assert legal_actions(offered) == (DiscardPurchaseOffer(),)
    with pytest.raises(ValueError, match="illegal action"):
        step(offered, BuyPurchaseOffer())

    _, full = _combat()
    full.potion_capacity = 1
    full.potions = [WEAK_POTION]
    offered = step(step(full, UseRelic(0)), ChooseCourierDeck("potion"))
    bought = step(offered, BuyPurchaseOffer())
    assert bought.pending_potions == [WEAK_POTION]
    assert DiscardPendingPotion(0) in legal_actions(bought)
    assert step(bought, DiscardPendingPotion(0)).pending_potions == []


def test_offer_encoder_exposes_gold_and_both_item_decks():
    tokens = mechanic_tokens(SOURCE)
    resources = {token.resource for token in tokens
                 if token.effect_type == EffectType.OFFER_COURIER_PURCHASE}
    assert resources == {Resource.PLAYER_GOLD, Resource.OWNED_POTIONS,
                         Resource.OWNED_RELICS}


def test_courier_locks_loaded_die_before_opening_deck_choice():
    _, combat = _combat(relics=(SOURCE, LOADED_DIE, TOOLBOX))
    assert not combat.die_roll_locked
    choosing = step(combat, UseRelic(0))
    assert choosing.die_roll_locked
    assert choosing.pending_courier_deck_choice
    assert not combat.die_roll_locked
