"""Mayhem can be used once, and unused activations fire before turn end."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseAutoplayOrder, ContinueAutoplay, EffectType,
                           EndTurn, PlayQueuedCard, ResolvePendingEndTurn,
                           Resource, UsePower, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.powers import MAYHEM, POWERS


def _state(stacks: int = 1):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.player_power_definitions[MAYHEM.key] = MAYHEM
    state.power_stacks[MAYHEM.key] = stacks
    state.hand = []
    state.draw_pile = [STRIKE_RED.key] * stacks
    return state


def test_mayhem_stacks_play_cards_sequentially_and_only_once_per_turn():
    state = _state(2)
    pending = step(state, UsePower(MAYHEM.key))
    assert pending.autoplay_chain_remaining == 1
    first = step(step(pending, ChooseAutoplayOrder((0,))), PlayQueuedCard())
    assert first.enemy_hp == 19
    second_draw = step(first, ContinueAutoplay())
    final = step(step(second_draw, ChooseAutoplayOrder((0,))), PlayQueuedCard())
    assert final.enemy_hp == 18
    assert final.energy == 3
    assert final.discard_pile == [STRIKE_RED.key, STRIKE_RED.key]
    assert UsePower(MAYHEM.key) not in legal_actions(final)
    assert not step(final, EndTurn()).pending_end_turn_after_autoplay


def test_unused_mayhem_auto_activates_at_end_turn():
    state = _state()
    pending = step(state, EndTurn())
    assert pending.pending_end_turn_after_autoplay
    assert pending.pending_autoplay_cards == (STRIKE_RED.key,)
    played = step(step(pending, ChooseAutoplayOrder((0,))), PlayQueuedCard())
    assert legal_actions(played) == (ResolvePendingEndTurn(),)
    ended = step(played, ResolvePendingEndTurn())
    assert ended.enemy_hp == 19
    assert ended.turn == state.turn + 1


def test_mayhem_power_registry_and_mechanic_inputs():
    assert POWERS[MAYHEM.key] is MAYHEM
    tokens = mechanic_tokens(MAYHEM)
    assert any(token.effect_type == EffectType.DRAW_AND_QUEUE_PLAY
               for token in tokens)
    assert any(token.kind == 102 and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
