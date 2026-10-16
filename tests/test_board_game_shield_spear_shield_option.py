"""Shield's option invokes the rear enemy's move-dependent facing penalty."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseCardOption, Effect, EffectType, EnemyDefinition,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SHIELD_SPEAR_SHIELD
from spire_rl.game.definitions import ScriptedEnemyMove


def test_shield_option_faces_second_enemy_without_playing_card():
    spear = EnemyDefinition("spear_fixture", 8, 0)
    shield = EnemyDefinition("shield_fixture", 8, 0,
                             scripted_moves=(ScriptedEnemyMove("defend", ()),),
                             facing_effects_by_move=((
                                 Effect(EffectType.LOSE_ENERGY, 1, Target.SELF),),))
    state = new_game(deck=(), enemies=(spear, shield))
    state.pending_card_options = (SHIELD_SPEAR_SHIELD,)
    result = step(state, ChooseCardOption(0))
    assert result.energy == state.energy - 1
    assert result.cards_played_this_turn == state.cards_played_this_turn
    assert CARDS[SHIELD_SPEAR_SHIELD.key] is SHIELD_SPEAR_SHIELD
    assert not SHIELD_SPEAR_SHIELD.playable
    assert any(token.effect_type == EffectType.RESOLVE_FACING_EFFECTS
               for token in mechanic_tokens(SHIELD_SPEAR_SHIELD))
