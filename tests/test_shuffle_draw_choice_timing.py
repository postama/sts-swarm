"""A shuffle choice resolves before the newly shuffled card is drawn."""

from spire_rl.game import (CardDefinition, CardKind, ChooseAutoplayOrder,
                           ChooseEnemyTarget, Effect, EffectType,
                           DiscardCard, EndTurn, EnemyDefinition, PlayCard, PotionDefinition,
                           PowerDefinition, RelicDefinition, Target, Trigger,
                           TriggeredEffect, UsePotion, UseRelic, legal_actions,
                           new_game, step)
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


def test_later_card_effects_wait_until_shuffle_choice_and_draw_finish():
    draw_then_block = CardDefinition("draw_then_block", 0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={DRAWN.key: DRAWN,
                                     draw_then_block.key: draw_then_block},
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.hand = [draw_then_block.key]
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    assert (pending.hand, pending.block, pending.discard_pile) == ([], 0, [])
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block, chosen.discard_pile) == (
        [DRAWN.key], 5, [draw_then_block.key])
    assert [member.hp for member in chosen.enemy_members] == [8, 7]


def test_later_potion_effects_wait_until_shuffle_choice_and_draw_finish():
    potion = PotionDefinition("draw_then_block", (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={DRAWN.key: DRAWN}, potions=(potion,),
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, UsePotion(0))
    assert (pending.hand, pending.block) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block) == ([DRAWN.key], 5)
    assert [member.hp for member in chosen.enemy_members] == [8, 7]


def test_later_relic_effects_wait_until_shuffle_choice_and_draw_finish():
    relic = RelicDefinition("draw_then_block", (), active_effects=(
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
    ), active_uses_per_combat=1)
    state = new_game(deck=(), cards={DRAWN.key: DRAWN}, relics=(relic,),
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, UseRelic(0))
    assert (pending.hand, pending.block) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block) == ([DRAWN.key], 5)
    assert [member.hp for member in chosen.enemy_members] == [8, 7]


def test_multi_card_draw_keeps_cards_after_the_shuffle_hidden_until_choice():
    first = CardDefinition("first_draw", 0, ())
    potion = PotionDefinition("draw_two", (
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    ))
    state = new_game(deck=(), cards={first.key: first, DRAWN.key: DRAWN},
                     potions=(potion,), enemies=ENEMIES, enemy_rows=(0, 1))
    state.draw_pile = [first.key]
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, UsePotion(0))
    assert (pending.hand, pending.block) == ([first.key], 0)
    assert pending.draw_pile == [DRAWN.key]
    chosen = step(pending, ChooseEnemyTarget(0))
    assert (chosen.hand, chosen.block) == ([first.key, DRAWN.key], 2)
    assert [member.hp for member in chosen.enemy_members] == [7, 8]


def test_queued_play_receives_card_drawn_after_shuffle_choice():
    potion = PotionDefinition("draw_and_queue", (
        Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF),
    ))
    state = new_game(deck=(), cards={DRAWN.key: DRAWN}, potions=(potion,),
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, UsePotion(0))
    assert pending.pending_autoplay_cards == ()
    assert pending.hand == []
    chosen = step(pending, ChooseEnemyTarget(1))
    assert chosen.pending_autoplay_cards == (DRAWN.key,)
    assert legal_actions(chosen) == (ChooseAutoplayOrder((0,)),)


def test_conditional_skill_block_waits_for_shuffle_choice_and_draw():
    skill = CardDefinition("skill_drawn", 0, (), card_kind=CardKind.SKILL)
    potion = PotionDefinition("skill_draw", (
        Effect(EffectType.DRAW_ONE_GAIN_BLOCK_IF_SKILL, 3, Target.SELF),
    ))
    state = new_game(deck=(), cards={skill.key: skill}, potions=(potion,),
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.discard_pile = [skill.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    pending = step(state, UsePotion(0))
    assert (pending.hand, pending.block) == ([], 0)
    chosen = step(pending, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block) == ([skill.key], 3)


def test_draw_then_discard_waits_for_shuffle_choice_before_discard_choice():
    held = CardDefinition("held", 0, ())
    state = new_game(deck=(), cards={held.key: held, DRAWN.key: DRAWN},
                     enemies=ENEMIES, enemy_rows=(0, 1))
    state.hand = [held.key]
    state.discard_pile = [DRAWN.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER))
    _resolve(state, Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1, Target.SELF))
    assert (state.hand, state.pending_discard_count) == ([held.key], 0)
    assert legal_actions(state) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    chosen = step(state, ChooseEnemyTarget(1))
    assert (chosen.hand, chosen.block, chosen.pending_discard_count) == (
        [held.key, DRAWN.key], 2, 1)
    assert legal_actions(chosen) == (DiscardCard(0), DiscardCard(1))
