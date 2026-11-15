"""Surrounded offers both facing choices after enemy intents are known."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseCardOption, Effect, EffectType, EnemyDefinition,
                           EndTurn, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import SHIELD_SPEAR_SHIELD, SHIELD_SPEAR_SPEAR
from spire_rl.game.content.board_game.powers import SURROUNDED
from spire_rl.game.definitions import ScriptedEnemyMove


def test_surrounded_choices_are_deferred_until_intents_are_declared():
    spear = EnemyDefinition("spear_fixture", 8, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.PLAYER, power=SURROUNDED),),
                            scripted_moves=(ScriptedEnemyMove("wait", ()),))
    shield = EnemyDefinition("shield_fixture", 8, 0,
                             scripted_moves=(ScriptedEnemyMove("wait", ()),))
    state = new_game(deck=(), enemies=(spear, shield))
    assert state.pending_card_options == (SHIELD_SPEAR_SHIELD, SHIELD_SPEAR_SPEAR)
    assert legal_actions(state) == (ChooseCardOption(0), ChooseCardOption(1))
    chosen = step(state, ChooseCardOption(0))
    assert chosen.pending_card_options == ()
    chosen.enemy_hp = 0
    chosen.enemy_members[0].hp = 0
    assert step(chosen, EndTurn()).pending_card_options == ()
    assert any(token.effect_type == EffectType.CHOOSE_CARD_OPTION
               for token in mechanic_tokens(SURROUNDED))


def test_surrounded_still_offers_both_choices_after_shield_dies():
    spear = EnemyDefinition("spear_fixture_survivor", 8, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.PLAYER, power=SURROUNDED),),
                            scripted_moves=(ScriptedEnemyMove("wait", ()),))
    shield = EnemyDefinition("shield_fixture_fallen", 8, 0,
                             scripted_moves=(ScriptedEnemyMove("wait", ()),))
    state = step(new_game(deck=(), enemies=(spear, shield)), ChooseCardOption(0))
    state.enemy_members[1].hp = 0
    after = step(state, EndTurn())
    assert after.pending_card_options == (SHIELD_SPEAR_SHIELD, SHIELD_SPEAR_SPEAR)
    assert legal_actions(after) == (ChooseCardOption(0), ChooseCardOption(1))
