from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, DeclineTwoDieCopy, EffectType,
                           LockDieRoll, SelectDieRoll, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW
from spire_rl.game.content.board_game.powers import TRIGGER_TWO_DIE_ABILITY
from spire_rl.game.content.board_game.relics import (HORN_CLEAT, LOADED_DIE,
                                                     NILRYS_CODEX, RELICS)


def test_nilrys_codex_draws_one_card_on_die_two():
    state = new_game(seed=4, deck=(), cards=CARDS,
                     relics=(NILRYS_CODEX,), potions=(GAMBLERS_BREW,),
                     enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    selected = step(state, SelectDieRoll(2))
    locked = step(selected, LockDieRoll())
    assert locked.enemy_roll == 2
    assert locked.hand == ["BGStrike_R"]
    assert locked.die_copy_two == 0


def test_nilrys_codex_die_four_copies_a_compatible_two_ability():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, HORN_CLEAT),
                     enemy_attack=0)
    assert state.enemy_roll == 4
    assert state.power_stacks[TRIGGER_TWO_DIE_ABILITY.key] == 1
    assert legal_actions(state) == (CopyDieAbility(0), CopyDieAbility(1),
                                    DeclineTwoDieCopy())
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 1
    assert copied.die_copy_two == 0


def test_nilrys_codex_can_copy_its_own_draw_ability():
    state = new_game(seed=1, deck=(), cards=CARDS,
                     relics=(NILRYS_CODEX,), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    copied = step(state, CopyDieAbility(0))
    assert copied.hand == ["BGStrike_R"]
    assert copied.die_copy_two == 0


def test_nilrys_copy_stacks_with_loaded_die_block_on_four():
    state = new_game(seed=1, deck=(),
                     relics=(LOADED_DIE, NILRYS_CODEX, HORN_CLEAT),
                     enemy_attack=0)
    assert state.enemy_roll == 4
    assert state.block == 1
    assert state.die_copy_two == 1
    copied = step(state, CopyDieAbility(2))
    assert copied.block == 2


def test_nilrys_codex_encoder_marks_both_rolls_and_two_eligibility():
    assert RELICS[NILRYS_CODEX.key] is NILRYS_CODEX
    tokens = mechanic_tokens(NILRYS_CODEX)
    assert sum(t.trigger == Trigger.DIE_LOCK for t in tokens) == 2
    assert any(t.trigger == Trigger.DIE_ABILITY for t in tokens)
    assert any(t.kind == 30 for t in tokens)
    assert any(t.effect_type == EffectType.DRAW_CARDS for t in tokens)
    assert any(t.effect_type == EffectType.GRANT_DIE_COPY_TWO for t in tokens)
