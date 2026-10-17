from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, EndTurn, Resource, Target,
                           Trigger, new_game, new_run, pay_relic, step)
from spire_rl.game.content.board_game.relics import LOADED_DIE, RED_MASK, RELICS


def test_red_mask_source_trade_price_is_seven_gold():
    assert RED_MASK.price == 7


def test_red_mask_applies_weak_on_five_or_six():
    for seed, roll, weak in ((6, 5, 1), (0, 6, 1), (1, 4, 0)):
        state = new_game(seed=seed, deck=(), relics=(RED_MASK,), enemy_attack=3)
        assert (state.enemy_roll, state.enemy_weak) == (roll, weak)


def test_red_mask_weak_reduces_next_attack_and_copy_stacks():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, RED_MASK),
                     enemy_attack=3)
    assert state.enemy_weak == 1
    copied = step(state, CopyDieAbility(1))
    assert copied.enemy_weak == 2
    next_turn = step(copied, EndTurn())
    assert next_turn.player_hp == state.player_hp - 2
    assert next_turn.enemy_weak <= 2


def test_red_mask_encoder_marks_die_range_and_weak():
    assert RELICS[RED_MASK.key] is RED_MASK
    tokens = mechanic_tokens(RED_MASK)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    status = [t for t in tokens if t.effect_type == EffectType.APPLY_WEAK]
    assert len(status) == 2
    assert all(t.target == Target.ENEMY for t in status)
    assert any(t.enemy_roll_condition and t.min_enemy_roll < t.max_enemy_roll
               for t in status)


def test_red_mask_can_be_given_as_event_payment():
    run = new_run((), {}, player_hp=10, relics=(RED_MASK,))
    assert pay_relic(run, 0).relics == ()
    assert any(t.kind == 146 and t.resource == Resource.OWNED_RELICS
               for t in mechanic_tokens(RED_MASK))
