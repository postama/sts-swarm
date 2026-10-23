"""Different hand-card end-of-turn effects resolve in the player's chosen order."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseAutoplayOrder, ChooseEndTurnHandOrder, EndTurn,
                           PlayQueuedCard, ResolvePendingEndTurn, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import BURN, CARDS, SHAME, STRIKE_RED
from spire_rl.game.content.board_game.powers import MAYHEM as MAYHEM_POWER
from spire_rl.game.definitions import DamageKind, EffectType, Trigger


def test_shame_and_burn_can_resolve_in_either_order():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURN.key, SHAME.key]
    state.block = 1

    pending = step(state, EndTurn())
    assert pending.pending_end_turn_hand_order
    assert pending.turn == state.turn
    assert set(legal_actions(pending)) == {
        ChooseEndTurnHandOrder((0, 1)),
        ChooseEndTurnHandOrder((1, 0)),
    }

    burn_first = step(pending, ChooseEndTurnHandOrder((0, 1)))
    shame_first = step(pending, ChooseEndTurnHandOrder((1, 0)))
    assert (burn_first.player_hp, burn_first.turn) == (state.player_hp, state.turn + 1)
    assert (shame_first.player_hp, shame_first.turn) == (state.player_hp - 1,
                                                       state.turn + 1)
    assert (state.player_hp, state.block, state.turn) == (30, 1, 1)


def test_duplicate_burns_do_not_create_duplicate_order_choices():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [BURN.key, BURN.key, SHAME.key]
    pending = step(state, EndTurn())
    assert set(legal_actions(pending)) == {
        ChooseEndTurnHandOrder((0, 1, 2)),
        ChooseEndTurnHandOrder((0, 2, 1)),
        ChooseEndTurnHandOrder((2, 0, 1)),
    }

    identical = new_game(deck=(), cards=CARDS, enemy_attack=0)
    identical.hand = [BURN.key, BURN.key]
    assert not step(identical, EndTurn()).pending_end_turn_hand_order


def test_hand_order_choice_follows_autoplay_and_preserves_metallicize_timing():
    state = new_game(deck=(), cards=CARDS, enemy_attack=1)
    state.hand = [BURN.key, SHAME.key]
    state.draw_pile = [STRIKE_RED.key]
    state.block = 1
    state.player_metallicize = 1
    state.player_power_definitions[MAYHEM_POWER.key] = MAYHEM_POWER
    state.power_stacks[MAYHEM_POWER.key] = 1

    pending = step(state, EndTurn(cards_before_metallicize=True))
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    queued = step(chosen, PlayQueuedCard())
    hand_order = step(queued, ResolvePendingEndTurn())
    assert hand_order.pending_end_turn_hand_order
    assert hand_order.pending_end_turn_metallicize_after_cards
    assert set(legal_actions(hand_order)) == {
        ChooseEndTurnHandOrder((0, 1)), ChooseEndTurnHandOrder((1, 0))}

    burn_first = step(hand_order, ChooseEndTurnHandOrder((0, 1)))
    shame_first = step(hand_order, ChooseEndTurnHandOrder((1, 0)))
    assert burn_first.player_hp == state.player_hp
    assert shame_first.player_hp == state.player_hp - 1
    assert not burn_first.pending_end_turn_hand_order
    assert not burn_first.pending_end_turn_metallicize_after_cards


def test_hand_effects_keep_timing_and_damage_kind_in_model_inputs():
    shame = mechanic_tokens(SHAME)
    burn = mechanic_tokens(BURN)
    assert any(token.trigger == Trigger.END_TURN for token in shame)
    assert any(token.effect_type == EffectType.LOSE_BLOCK for token in shame)
    assert any(token.trigger == Trigger.END_TURN for token in burn)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.damage_kind == DamageKind.THORNS for token in burn)
