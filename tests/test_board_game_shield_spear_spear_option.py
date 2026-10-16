"""Spear's option invokes the front enemy's facing penalty."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseCardOption, Effect, EffectType, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SHIELD_SPEAR_SPEAR
from spire_rl.game.definitions import ScriptedEnemyMove


def test_spear_option_faces_first_enemy_without_playing_card():
    spear = EnemyDefinition("spear_fixture", 8, 0,
                            scripted_moves=(ScriptedEnemyMove("attack", ()),),
                            facing_effects_by_move=((
                                Effect(EffectType.PREVENT_DRAW, 0, Target.SELF),),))
    shield = EnemyDefinition("shield_fixture", 8, 0)
    state = new_game(deck=(), enemies=(spear, shield))
    state.pending_card_options = (SHIELD_SPEAR_SPEAR,)
    result = step(state, ChooseCardOption(0))
    assert result.no_draw
    assert result.cards_played_this_turn == state.cards_played_this_turn
    assert CARDS[SHIELD_SPEAR_SPEAR.key] is SHIELD_SPEAR_SPEAR
    assert not SHIELD_SPEAR_SPEAR.playable
    assert any(token.effect_type == EffectType.RESOLVE_FACING_EFFECTS
               for token in mechanic_tokens(SHIELD_SPEAR_SPEAR))
