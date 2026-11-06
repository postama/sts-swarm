import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, CopyDieAbility, EffectType,
                           EndTurn, EnemyDefinition, Resource, Target, Trigger,
                           legal_actions, new_game, new_run, pay_relic, step)
from spire_rl.game.content.board_game.relics import LOADED_DIE, RED_MASK, RELICS


def test_red_mask_source_trade_price_is_seven_gold():
    assert RED_MASK.price == 7


def test_red_mask_applies_weak_on_five_or_six():
    for seed, roll in ((3, 1), (11, 2), (4, 3), (1, 4), (6, 5), (0, 6)):
        state = new_game(seed=seed, deck=(), relics=(RED_MASK,), enemy_attack=3)
        assert state.enemy_roll == roll
        if roll >= 5:
            assert state.enemy_weak == 0
            state = step(state, ChooseEnemyTarget(0))
        assert state.enemy_weak == int(roll >= 5)


def test_red_mask_weak_reduces_next_attack_and_copy_stacks():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, RED_MASK),
                     enemy_attack=3)
    state = step(state, ChooseEnemyTarget(0))
    assert state.enemy_weak == 1
    copied = step(state, CopyDieAbility(1))
    copied = step(copied, ChooseEnemyTarget(0))
    assert copied.enemy_weak == 2
    next_turn = step(copied, EndTurn())
    assert next_turn.player_hp == state.player_hp - 2
    assert next_turn.enemy_weak <= 2


def test_red_mask_chooses_which_enemy_receives_weak():
    state = new_game(seed=0, deck=(), relics=(RED_MASK,),
                     enemies=(EnemyDefinition("first", 8, 2),
                              EnemyDefinition("second", 8, 2)))
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(state, ChooseEnemyTarget(1))
    assert (chosen.enemy_weak, chosen.enemy_members[1].weak) == (0, 1)


def test_red_mask_encoder_marks_die_range_and_weak():
    assert RELICS[RED_MASK.key] is RED_MASK
    tokens = mechanic_tokens(RED_MASK)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    status = [t for t in tokens if t.effect_type == EffectType.APPLY_WEAK]
    assert len(status) == 2
    assert all(t.target == Target.CHOSEN_ENEMY for t in status)
    conditioned = [t for t in status if t.enemy_roll_condition]
    assert len(conditioned) == 1
    assert conditioned[0].min_enemy_roll == math.log1p(5)
    assert conditioned[0].max_enemy_roll == math.log1p(6)
    assert conditioned[0].amount == math.log1p(1)


def test_red_mask_can_be_given_as_event_payment():
    run = new_run((), {}, player_hp=10, relics=(RED_MASK,))
    assert pay_relic(run, 0).relics == ()
    assert any(t.kind == 146 and t.resource == Resource.OWNED_RELICS
               for t in mechanic_tokens(RED_MASK))
