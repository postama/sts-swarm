from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import (CAPTAINS_WHEEL, LOADED_DIE,
                                                     POCKETWATCH, RELICS)


def test_pocketwatch_draws_three_on_locked_three():
    on_three = new_game(seed=4, deck=("BGStrike_R",) * 5,
                        cards=CARDS, hand_size=1, relics=(POCKETWATCH,))
    off_three = new_game(seed=0, deck=("BGStrike_R",) * 5,
                         cards=CARDS, hand_size=1, relics=(POCKETWATCH,))
    assert on_three.enemy_roll == 3
    assert len(on_three.hand) == 4
    assert off_three.enemy_roll != 3
    assert len(off_three.hand) == 1


def test_pocketwatch_and_captains_wheel_share_one_roll():
    state = new_game(seed=4, deck=("BGStrike_R",) * 5, cards=CARDS, hand_size=1,
                     relics=(POCKETWATCH, CAPTAINS_WHEEL))
    assert state.enemy_roll == 3
    assert len(state.hand) == 4
    assert state.block == 3


def test_pocketwatch_encoder_marks_die_three_and_draw():
    assert RELICS[POCKETWATCH.key] is POCKETWATCH
    tokens = mechanic_tokens(POCKETWATCH)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    draw = next(t for t in tokens if t.effect_type == EffectType.DRAW_CARDS)
    assert draw.enemy_roll_condition == 1
    assert draw.amount > 0


def test_pocketwatch_ability_can_be_copied_on_die_six():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, POCKETWATCH), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"] * 3
    copied = step(state, CopyDieAbility(1))
    assert copied.hand == ["BGStrike_R"] * 3
    assert copied.die_copy_any == 0
