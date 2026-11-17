"""Spear's hits, Dazed generation, and facing Burn match the source."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseCardOption, EndTurn, EffectType, Target, new_game, step
from spire_rl.game.content.board_game.cards import SHIELD_SPEAR_SPEAR
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIRE_SPEAR
from spire_rl.game.content.board_game.powers import DIFFERENT_ROWS


def test_spire_spear_cycle_and_facing_burn():
    state = new_game(deck=(), enemy=SPIRE_SPEAR, player_hp=100)
    assert state.enemy_hp == 42
    assert state.enemy_power_stacks[DIFFERENT_ROWS.key] == 1
    state = step(state, EndTurn())
    assert state.player_hp == 96
    state = step(state, EndTurn())
    assert sum(pile.count("BGDazed") for pile in (
        state.hand, state.draw_pile, state.discard_pile,
        state.exhaust_pile)) == 2
    state = step(state, EndTurn())
    assert state.player_hp == 87
    assert state.enemy_move_index == 0
    state.pending_card_options = (SHIELD_SPEAR_SPEAR,)
    state = step(state, ChooseCardOption(0))
    assert state.discard_pile.count("BGBurn") == 2


def test_spire_spear_piercer_resolves_two_hits_against_block():
    state = new_game(deck=(), enemy=SPIRE_SPEAR, player_hp=100)
    state.block = 3
    hit = step(state, EndTurn())
    assert (hit.player_hp, hit.block) == (99, 0)
    assert hit.enemy_move_index == 1


def test_spire_spear_registered_and_encodes_facing_penalty():
    assert ENEMIES[SPIRE_SPEAR.key] is SPIRE_SPEAR
    tokens = mechanic_tokens(SPIRE_SPEAR)
    assert sum(token.kind == 22 for token in tokens) == 3
    assert all(effect.target == Target.ALL_PLAYERS
               for move in SPIRE_SPEAR.scripted_moves for effect in move.effects)
    assert all(effect.target == Target.PLAYER
               for effects in SPIRE_SPEAR.facing_effects_by_move
               for effect in effects)
    assert any(token.effect_type == EffectType.ADD_TO_DISCARD
               for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
    assert sum(effect.type == EffectType.DEAL_DAMAGE for effect in
               SPIRE_SPEAR.scripted_moves[0].effects) == 2
