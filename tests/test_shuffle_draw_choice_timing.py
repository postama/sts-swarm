"""A shuffle choice resolves before the newly shuffled card is drawn."""

from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EndTurn, EnemyDefinition, PotionDefinition,
                           PowerDefinition, Target, Trigger, TriggeredEffect,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.engine import _resolve


DRAWN = CardDefinition("timed_drawn", 0, (), on_draw_effects=(
    Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
))
DRAW = PotionDefinition("timed_draw", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))
POWER = PowerDefinition("timed_shuffle_row", (), (
    TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW),
    )),
))
ENEMIES = (EnemyDefinition("first", 8, 0), EnemyDefinition("second", 8, 0))


def _state(*, potion: bool):
    state = new_game(deck=(), cards={DRAWN.key: DRAWN},
                     potions=(DRAW,) if potion else (),
                     enemies=ENEMIES, enemy_rows=(0, 1), hand_size=1)
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    return state


def test_potion_draw_waits_for_shuffle_row_choice_before_revealing_card():
    state = _state(potion=True)
    pending = step(state, UsePotion(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    assert (pending.hand, pending.block) == ([], 0)
    assert pending.draw_pile == [DRAWN.key]
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block) == ([DRAWN.key], 2)
    assert [member.hp for member in chosen.enemy_members] == [8, 7]


def test_start_turn_draw_and_after_draw_trigger_wait_for_row_choice():
    state = _state(potion=False)
    pending = step(state, EndTurn())
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    assert (pending.hand, pending.block) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(0))
    assert (chosen.hand, chosen.block, chosen.turn) == ([DRAWN.key], 2, 2)
    assert [member.hp for member in chosen.enemy_members] == [7, 8]
