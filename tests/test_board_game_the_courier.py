"""The Courier's once-per-combat relic and potion purchase choices."""

from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BuyPurchaseOffer, ChooseCourierDeck, EffectType,
                           EndTurn, EnemyDefinition, Resource, UseRelic, begin_combat,
                           claim_relic_reward, equip_relic, legal_actions,
                           new_run, skip_relic_reward, step)
from spire_rl.game.content.board_game.relics import (ANCHOR, CALLING_BELL,
                                                      RELICS, THE_COURIER)


def test_courier_buys_relic_from_shared_deck_once_per_combat():
    run = new_run((), {}, player_hp=10, gold=8, relics=(THE_COURIER,),
                  relic_deck=(ANCHOR.key,))
    combat = begin_combat(run, EnemyDefinition("dummy", 5, 0))
    offered = step(step(combat, UseRelic(0)), ChooseCourierDeck("relic"))
    bought = step(offered, BuyPurchaseOffer())
    assert bought.player_gold == 2
    assert bought.relics == (THE_COURIER, ANCHOR)
    assert UseRelic(0) not in legal_actions(bought)
    assert UseRelic(0) not in legal_actions(step(bought, EndTurn()))
    fresh = begin_combat(run, EnemyDefinition("next dummy", 5, 0))
    assert UseRelic(0) in legal_actions(fresh)


def test_calling_bell_can_now_offer_the_courier_as_a_playable_relic():
    run = new_run((), {}, player_hp=10,
                  relic_deck=(THE_COURIER.key, ANCHOR.key))
    bell = equip_relic(run, CALLING_BELL)
    obtained = claim_relic_reward(bell, 0)
    assert THE_COURIER in obtained.relics
    assert obtained.pending_relic_rewards == (ANCHOR.key, THE_COURIER.key)
    assert skip_relic_reward(obtained, 0).pending_relic_rewards == (THE_COURIER.key,)


def test_courier_model_input_exposes_purchase_resources():
    assert RELICS[THE_COURIER.key] is THE_COURIER
    assert THE_COURIER.active_uses_per_combat == 1
    tokens = mechanic_tokens(THE_COURIER)
    assert any(token.kind == 29 and token.amount == log1p(1) for token in tokens)
    assert {token.resource for token in tokens
            if token.effect_type == EffectType.OFFER_COURIER_PURCHASE} == {
                Resource.PLAYER_GOLD, Resource.OWNED_POTIONS, Resource.OWNED_RELICS}
