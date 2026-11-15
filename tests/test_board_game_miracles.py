import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, CardDefinition, ChooseAutoplayOrder,
                           ChooseScryDiscards, Effect, EffectType, EndTurn,
                           EnemyDefinition,
                           PlayCard, PlayQueuedCard, Resource, Target, Trigger,
                           UseMiracle, begin_combat, legal_actions, new_game, new_run,
                           step)
from spire_rl.game.content.board_game.relics import MIRACLES
from spire_rl.game.content.board_game.cards import (CARDS, DEVA_FORM, HAVOC,
                                                     PRAY, PROSTRATE)
from spire_rl.game.content.board_game.powers import DEVA_FORM as DEVA_FORM_POWER, POWERS
from spire_rl.game.engine import _resolve


def test_miracle_relic_starts_with_one_and_converts_it_to_energy():
    state = new_game(deck=(), relics=(MIRACLES,), enemy_attack=0,
                     character=BoardGameClass.WATCHER)
    assert state.miracles == 1
    assert UseMiracle() in legal_actions(state)
    state.energy = 0
    converted = step(state, UseMiracle())
    assert (converted.energy, converted.miracles) == (1, 0)
    assert (state.energy, state.miracles) == (0, 1)


def test_miracle_relic_does_not_start_with_charge_for_other_characters():
    for character in (BoardGameClass.IRONCLAD, BoardGameClass.SILENT,
                      BoardGameClass.DEFECT):
        state = new_game(deck=(), relics=(MIRACLES,), enemy_attack=0,
                         character=character)
        assert state.miracles == 0
        assert UseMiracle() not in legal_actions(state)
    run = new_run((), {}, player_hp=10, relics=(MIRACLES,),
                  character=BoardGameClass.SILENT)
    combat = begin_combat(run, EnemyDefinition("dummy", 10, 0))
    assert combat.miracles == 0


def test_non_watcher_can_still_gain_and_spend_miracles_from_cards():
    card = CardDefinition("gift_miracle_test", 0, (
        Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
    ))
    state = new_game(deck=(), cards={card.key: card}, relics=(MIRACLES,),
                     enemy_attack=0, character=BoardGameClass.SILENT)
    state.hand = [card.key]
    gained = step(state, PlayCard(0))
    assert gained.miracles == 1
    assert UseMiracle() in legal_actions(gained)
    assert step(gained, UseMiracle()).miracles == 0


def test_miracles_pay_only_card_cost_shortfall_including_x():
    fixed = CardDefinition("fixed_miracle_test", 3, ())
    x_card = CardDefinition("x_miracle_test", -1, (
        Effect(EffectType.GAIN_BLOCK, 0, Target.SELF, x_amount_per_energy=1),
    ))
    cards = {card.key: card for card in (fixed, x_card)}
    state = new_game(deck=(), cards=cards, relics=(MIRACLES,), enemy_attack=0)
    state.energy = 1
    state.miracles = 2
    state.hand = [fixed.key]
    paid = step(state, PlayCard(0))
    assert (paid.energy, paid.miracles) == (0, 0)
    state.hand = [x_card.key]
    assert PlayCard(0, x_energy=3) in legal_actions(state)
    x_paid = step(state, PlayCard(0, x_energy=3))
    assert (x_paid.block, x_paid.energy, x_paid.miracles) == (3, 0, 0)


def test_miracle_gain_caps_at_five_and_card_surplus_becomes_energy():
    card = CardDefinition("miracle_gain_test", 0, (
        Effect(EffectType.GAIN_MIRACLES, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_attack=0)
    state.energy = 0
    state.miracles = 4
    state.hand = [card.key]
    gained = step(state, PlayCard(0))
    assert (gained.miracles, gained.energy) == (5, 2)
    assert MIRACLES in gained.relics
    assert len(gained.relic_uses) == len(gained.relics)


def test_miracles_encode_resource_capacity_conversion_and_cost_payment():
    tokens = mechanic_tokens(MIRACLES)
    assert any(token.kind == 312
               and token.required_character == BoardGameClass.WATCHER
               for token in tokens)
    assert any(token.kind == 37 and token.resource == Resource.MIRACLES
               and token.amount == pytest.approx(math.log1p(5)) for token in tokens)
    assert any(token.kind == 83 and token.resource == Resource.CARD_COST
               for token in tokens)
    assert any(token.kind == 84 and token.resource == Resource.ENERGY
               for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES for token in tokens)


@pytest.mark.parametrize(("card", "block"), ((PROSTRATE, 1), (PROSTRATE.upgraded(), 2)))
def test_prostrate_gains_block_and_one_miracle(card, block):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert (played.block, played.energy, played.miracles) == (block, 2, 1)
    assert MIRACLES in played.relics
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES
               for token in mechanic_tokens(card))


@pytest.mark.parametrize(("card", "block"), ((PROSTRATE, 1), (PROSTRATE.upgraded(), 2)))
def test_prostrate_at_miracle_cap_converts_gain_to_energy(card, block):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = 5
    played = step(state, PlayCard(0))
    assert (played.block, played.miracles, played.energy) == (block, 5, 3)
    effects = [token for token in mechanic_tokens(card) if token.kind == 5]
    assert [(token.effect_type, token.resource, token.amount)
            for token in effects] == [
                (EffectType.GAIN_BLOCK, Resource.PLAYER_BLOCK, math.log1p(block)),
                (EffectType.GAIN_MIRACLES, Resource.MIRACLES, math.log1p(1)),
            ]


def test_autoplayed_prostrate_at_miracle_cap_does_not_gain_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = [PROSTRATE.key]
    state.miracles = 5
    chosen = step(step(state, PlayCard(0)), ChooseAutoplayOrder((0,)))
    played = step(chosen, PlayQueuedCard())
    assert (played.block, played.miracles, played.energy) == (1, 5, 2)
    assert not played.resolving_autoplay_card
    assert PROSTRATE.key in played.exhaust_pile

    miracle_tokens = mechanic_tokens(MIRACLES)
    assert any(token.kind == 317 and token.resource == Resource.ENERGY
               and token.effect_type == EffectType.GAIN_ENERGY
               and token.trigger == Trigger.CARD_PLAYED
               and token.amount == math.log1p(1) for token in miracle_tokens)


def test_autoplay_miracle_context_survives_scry_continuation():
    queued_card = CardDefinition("scry-then-miracle", 0, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
    ))
    cards = {**CARDS, queued_card.key: queued_card}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [HAVOC.key]
    state.draw_pile = [PROSTRATE.key, queued_card.key]
    state.miracles = 5
    chosen = step(step(state, PlayCard(0)), ChooseAutoplayOrder((0,)))
    pending = step(chosen, PlayQueuedCard())
    assert pending.pending_scry_cards == (PROSTRATE.key,)
    assert pending.resolving_autoplay_card
    resolved = step(pending, ChooseScryDiscards())
    assert (resolved.energy, resolved.miracles) == (2, 5)
    assert not resolved.resolving_autoplay_card


@pytest.mark.parametrize(("card", "miracles"), ((PRAY, 1), (PRAY.upgraded(), 2)))
def test_pray_gains_miracles_before_drawing_then_prevents_further_draw(card, miracles):
    state = new_game(deck=(PROSTRATE.key, PROSTRATE.upgraded().key), cards=CARDS,
                     hand_size=1, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [PROSTRATE.key, PROSTRATE.upgraded().key]
    played = step(state, PlayCard(0))
    assert (played.miracles, played.energy, len(played.hand), played.no_draw) == (
        miracles, 2, 2, True)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.amount == pytest.approx(math.log1p(miracles))
               for token in mechanic_tokens(card))


@pytest.mark.parametrize(("card", "per_turn"), ((DEVA_FORM, 1), (DEVA_FORM.upgraded(), 2)))
def test_deva_form_stacks_miracle_gain_on_turn_start_without_overflow_energy(card, per_turn):
    assert POWERS[DEVA_FORM_POWER.key] is DEVA_FORM_POWER
    assert card.effects[0].power is DEVA_FORM_POWER
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert played.miracles == 0
    assert played.power_stacks["BGDevaFormPower"] == per_turn
    next_turn = step(played, EndTurn())
    assert next_turn.miracles == per_turn
    next_turn.miracles = 5
    capped = step(next_turn, EndTurn())
    assert (capped.miracles, capped.energy) == (5, 3)
    tokens = mechanic_tokens(card)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.amount == math.log1p(per_turn)
               for token in tokens)
    assert any(token.trigger == Trigger.TURN_START for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES for token in tokens)


def test_deva_form_power_scales_stacks_and_respects_miracle_cap():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 3, Target.SELF,
                           power=DEVA_FORM_POWER))
    first = step(state, EndTurn())
    second = step(first, EndTurn())
    assert (first.miracles, second.miracles) == (3, 5)
    assert (first.energy, second.energy) == (3, 3)
    trigger, = DEVA_FORM_POWER.triggered_effects
    assert trigger.trigger == Trigger.TURN_START
    assert trigger.scale_with_power_stacks
