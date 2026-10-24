"""Chosen row effects pause end-of-turn before the enemy acts."""

from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EndTurn, PowerDefinition, Target, Trigger,
                           TriggeredEffect, legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


ROW_HIT = Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW)
END_TURN_POWER = PowerDefinition("chosen-row-end-turn", (), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (ROW_HIT,)),
))
EXHAUST_POWER = PowerDefinition("chosen-row-exhaust", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (ROW_HIT,)),
))
BEFORE_CARDS_POWER = PowerDefinition("chosen-row-before-cards", (), (
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (ROW_HIT,)),
))
ETHEREAL = CardDefinition("chosen-row-ethereal", 0, (), ethereal=True)
END_TURN_HEAL = CardDefinition("chosen-row-end-turn-heal", 0, (),
                               end_turn_effects=(Effect(EffectType.HEAL, 1,
                                                        Target.SELF),))


def test_end_turn_row_choice_resolves_before_enemy_action():
    state = new_game(deck=(), enemy_hp=1, enemy_attack=3, player_hp=10)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=END_TURN_POWER))
    pending = step(state, EndTurn())
    assert (pending.enemy_hp, pending.player_hp, pending.turn) == (1, 10, 1)
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    won = step(pending, ChooseEnemyTarget(0))
    assert (won.enemy_hp, won.player_hp, won.winner) == (0, 10, "player")


def test_ethereal_exhaust_row_choice_resolves_before_enemy_action():
    state = new_game(deck=(), cards={ETHEREAL.key: ETHEREAL},
                     enemy_hp=1, enemy_attack=3, player_hp=10)
    state.hand = [ETHEREAL.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=EXHAUST_POWER))
    pending = step(state, EndTurn())
    assert pending.exhaust_pile == [ETHEREAL.key]
    assert (pending.enemy_hp, pending.player_hp, pending.turn) == (1, 10, 1)
    won = step(pending, ChooseEnemyTarget(0))
    assert (won.enemy_hp, won.player_hp, won.winner) == (0, 10, "player")


def test_pre_card_row_choice_resolves_before_end_turn_hand_effects():
    state = new_game(deck=(), cards={END_TURN_HEAL.key: END_TURN_HEAL},
                     enemy_hp=5, enemy_attack=0, player_hp=5, player_max_hp=10)
    state.hand = [END_TURN_HEAL.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=BEFORE_CARDS_POWER))
    pending = step(state, EndTurn())
    assert (pending.enemy_hp, pending.player_hp, pending.turn) == (5, 5, 1)
    assert legal_actions(pending) == (ChooseEnemyTarget(0),)
    selected = step(pending, ChooseEnemyTarget(0))
    assert (selected.enemy_hp, selected.player_hp, selected.turn) == (4, 6, 2)
