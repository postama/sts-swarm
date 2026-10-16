"""Turn-start facing choices use the declared move of the selected enemy."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           EnemyDefinition, PowerDefinition,
                           Target, Trigger, TriggeredEffect, ChooseCardOption,
                           legal_actions, new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


FRONT_OPTION = CardDefinition("face_front_fixture", 0, (
    Effect(EffectType.RESOLVE_FACING_EFFECTS, 0, Target.SELF),), playable=False)
REAR_OPTION = CardDefinition("face_rear_fixture", 0, (
    Effect(EffectType.RESOLVE_FACING_EFFECTS, 1, Target.SELF),), playable=False)
CHOICE = PowerDefinition("facing_choice_fixture", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_INTENT, 1.0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(FRONT_OPTION, REAR_OPTION), required_living_enemy_index=0),
    )),
))
FRONT = EnemyDefinition("front_facing_fixture", 8, 0,
                        prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                  Target.PLAYER, power=CHOICE),),
                        scripted_moves=(ScriptedEnemyMove("wait", ()),),
                        facing_effects_by_move=((Effect(EffectType.LOSE_ENERGY, 1,
                                                        Target.SELF),),))
REAR = EnemyDefinition("rear_facing_fixture", 8, 0,
                       scripted_moves=(ScriptedEnemyMove("wait", ()),),
                       facing_effects_by_move=((Effect(EffectType.PREVENT_DRAW, 0,
                                                       Target.SELF),),))


def test_facing_choice_resolves_only_selected_enemy_penalty():
    state = new_game(deck=(), enemies=(FRONT, REAR), enemy_rows=(1, 0))
    assert legal_actions(state) == (ChooseCardOption(0), ChooseCardOption(1))
    front = step(state, ChooseCardOption(0))
    rear = step(state, ChooseCardOption(1))
    assert front.energy == state.energy - 1 and not front.no_draw
    assert rear.energy == state.energy and rear.no_draw
    assert any(token.effect_type == EffectType.LOSE_ENERGY
               for token in mechanic_tokens(FRONT))
    assert any(token.effect_type == EffectType.PREVENT_DRAW
               for token in mechanic_tokens(REAR))
    assert any(token.kind == 182 for token in mechanic_tokens(CHOICE))


def test_facing_choice_skips_when_required_enemy_is_dead():
    state = new_game(deck=(), enemies=(FRONT, REAR))
    state = step(state, ChooseCardOption(0))
    state.enemy_hp = 0
    state.enemy_members[0].hp = 0
    next_turn = step(state, EndTurn())
    assert next_turn.pending_card_options == ()
