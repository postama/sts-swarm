"""A player's end-of-turn cards may resolve on either side of Metallicize."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, Target, ChooseAutoplayOrder, PlayQueuedCard,
                           ResolvePendingEndTurn, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import MAYHEM, METALLICIZE, SHAME, STRIKE_RED
from spire_rl.game.content.board_game.powers import MAYHEM as MAYHEM_POWER


BLOCK_LOSS = CardDefinition("test-end-turn-block-loss", 0, (),
                            card_kind=CardKind.CURSE, playable=False,
                            end_turn_effects=(
                                Effect(EffectType.LOSE_BLOCK, 1, Target.PLAYER),
                            ))


def test_end_turn_card_and_metallicize_have_both_legal_orders():
    state = new_game(deck=(), cards={BLOCK_LOSS.key: BLOCK_LOSS}, enemy_attack=1)
    state.hand = [BLOCK_LOSS.key]
    state.player_metallicize = 1
    assert EndTurn() in legal_actions(state)
    assert EndTurn(cards_before_metallicize=True) in legal_actions(state)
    metallicize_first = step(state, EndTurn())
    card_first = step(state, EndTurn(cards_before_metallicize=True))
    assert metallicize_first.player_hp == state.player_hp - 1
    assert card_first.player_hp == state.player_hp
    assert state.block == 0


def test_no_duplicate_end_turn_choice_without_both_abilities():
    state = new_game(deck=(), cards={BLOCK_LOSS.key: BLOCK_LOSS}, enemy_attack=0)
    state.hand = [BLOCK_LOSS.key]
    assert EndTurn(cards_before_metallicize=True) not in legal_actions(state)
    state.hand.clear()
    state.player_metallicize = 1
    assert EndTurn(cards_before_metallicize=True) not in legal_actions(state)


def test_end_turn_order_survives_autoplay_continuation():
    cards = {card.key: card for card in (MAYHEM, SHAME, STRIKE_RED)}
    state = new_game(deck=(), cards=cards, enemy_attack=1)
    state.hand = [SHAME.key]
    state.draw_pile = [STRIKE_RED.key]
    state.player_metallicize = 1
    state.player_power_definitions[MAYHEM_POWER.key] = MAYHEM_POWER
    state.power_stacks[MAYHEM_POWER.key] = 1
    pending = step(state, EndTurn(cards_before_metallicize=True))
    assert pending.pending_end_turn_cards_before_metallicize
    chosen = step(pending, ChooseAutoplayOrder((0,)))
    queued = step(chosen, PlayQueuedCard())
    ended = step(queued, ResolvePendingEndTurn())
    assert ended.player_hp == state.player_hp
    assert not ended.pending_end_turn_cards_before_metallicize


def test_ordered_abilities_keep_timing_and_block_mechanics_in_model_inputs():
    shame = mechanic_tokens(SHAME)
    metallicize = mechanic_tokens(METALLICIZE)
    assert any(token.trigger == Trigger.END_TURN for token in shame)
    assert any(token.effect_type == EffectType.LOSE_BLOCK for token in shame)
    assert any(token.effect_type == EffectType.GAIN_METALLICIZE
               for token in metallicize)
