import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseAutoplayOrder, EffectType, PlayQueuedCard,
                           Resource, UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (BACKFLIP, CARDS, DAZED,
                                                    DEFEND_WATCHER,
                                                    PROTECT, STRIKE_WATCHER)
from spire_rl.game.content.board_game.potions import DISTILLED_CHAOS, POTIONS


def test_distilled_chaos_plays_chosen_order_for_zero_energy():
    state = new_game(deck=(), cards=CARDS, potions=(DISTILLED_CHAOS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [STRIKE_WATCHER.key]
    state.draw_pile = [PROTECT.key, DEFEND_WATCHER.key, STRIKE_WATCHER.key]
    pending = step(state, UsePotion(0))
    assert pending.pending_autoplay_cards == (STRIKE_WATCHER.key,
                                              DEFEND_WATCHER.key, PROTECT.key)
    assert len(legal_actions(pending)) == 3
    chosen = pending
    for index in (2, 0, 0):
        chosen = step(chosen, ChooseAutoplayOrder((index,)))
        chosen = step(chosen, PlayQueuedCard())
    assert (chosen.enemy_hp, chosen.block, chosen.energy) == (19, 4, 3)
    assert chosen.hand == [STRIKE_WATCHER.key]
    assert chosen.discard_pile == [PROTECT.key, STRIKE_WATCHER.key,
                                   DEFEND_WATCHER.key]
    assert chosen.potions == []


@pytest.mark.parametrize("drawn", (0, 1, 2))
def test_distilled_chaos_handles_fewer_than_three_cards(drawn):
    state = new_game(deck=(), cards=CARDS, potions=(DISTILLED_CHAOS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [STRIKE_WATCHER.key] * drawn
    pending = step(state, UsePotion(0))
    assert len(pending.pending_autoplay_cards) == drawn
    if drawn:
        chosen = pending
        for _ in range(drawn):
            chosen = step(chosen, ChooseAutoplayOrder((0,)))
            chosen = step(chosen, PlayQueuedCard())
        assert chosen.enemy_hp == 20 - drawn
        assert chosen.energy == 3
    else:
        assert pending.autoplay_queue == ()


def test_distilled_chaos_chooses_next_card_after_backflip_draws():
    state = new_game(deck=(), cards=CARDS, potions=(DISTILLED_CHAOS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [DEFEND_WATCHER.key, PROTECT.key,
                       STRIKE_WATCHER.key, BACKFLIP.key]
    pending = step(state, UsePotion(0))
    assert pending.pending_autoplay_cards == (
        BACKFLIP.key, STRIKE_WATCHER.key, PROTECT.key)
    assert ChooseAutoplayOrder((0, 1, 2)) not in legal_actions(pending)

    after_backflip = step(step(pending, ChooseAutoplayOrder((0,))),
                          PlayQueuedCard())
    assert DEFEND_WATCHER.key in after_backflip.hand
    assert after_backflip.pending_autoplay_cards == (
        STRIKE_WATCHER.key, PROTECT.key)
    assert set(legal_actions(after_backflip)) == {
        ChooseAutoplayOrder((0,)), ChooseAutoplayOrder((1,))}


def test_distilled_chaos_encoder_exposes_draw_and_free_play_quantity():
    assert POTIONS[DISTILLED_CHAOS.key] is DISTILLED_CHAOS
    tokens = mechanic_tokens(DISTILLED_CHAOS)
    assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY
               and token.amount == pytest.approx(math.log1p(3)) for token in tokens)
    assert any(token.kind == 98 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
    assert any(token.kind == 100 and token.resource == Resource.ENERGY for token in tokens)


def test_distilled_chaos_skips_unplayable_dazed_and_continues_queue():
    state = new_game(deck=(), cards=CARDS, potions=(DISTILLED_CHAOS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = []
    state.draw_pile = [STRIKE_WATCHER.key, DAZED.key, PROTECT.key]
    pending = step(state, UsePotion(0))
    assert pending.pending_autoplay_cards == (
        PROTECT.key, DAZED.key, STRIKE_WATCHER.key)

    skipped = step(step(pending, ChooseAutoplayOrder((1,))), PlayQueuedCard())
    assert skipped.discard_pile == [DAZED.key]
    assert set(legal_actions(skipped)) == {
        ChooseAutoplayOrder((0,)), ChooseAutoplayOrder((1,))}

    chosen = step(step(skipped, ChooseAutoplayOrder((1,))), PlayQueuedCard())
    assert chosen.enemy_hp == 19
    finished = step(step(chosen, ChooseAutoplayOrder((0,))), PlayQueuedCard())
    assert finished.block == 3
    assert finished.energy == 3
