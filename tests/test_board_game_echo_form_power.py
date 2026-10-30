from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, PotionDefinition, Target, Trigger,
                           UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import ECHO_FORM, POWERS


def test_echo_form_power_stacks_set_next_turn_copy_limit():
    grant = PotionDefinition("test-two-echo", (
        Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=ECHO_FORM),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(grant,), enemy_attack=0)
    pending = step(state, UsePotion(0))
    assert (pending.echo_form_stacks, pending.echo_form_uses) == (2, 0)
    ready = step(pending, EndTurn())
    assert ready.echo_form_uses == 2
    ready.hand = ["BGStrike_R", "BGStrike_R", "BGStrike_R"]
    first = step(ready, PlayCard(0))
    second = step(first, PlayCard(0))
    third = step(second, PlayCard(0))
    assert (first.enemy_hp, first.echo_form_uses) == (28, 1)
    assert (second.enemy_hp, second.echo_form_uses) == (26, 0)
    assert third.enemy_hp == 25
    assert third.power_stacks[ECHO_FORM.key] == 2


def test_echo_form_power_encoder_marks_stack_and_turn_start():
    assert POWERS[ECHO_FORM.key] is ECHO_FORM
    tokens = mechanic_tokens(ECHO_FORM)
    assert any(t.effect_type == EffectType.GAIN_ECHO_FORM for t in tokens)
    assert any(t.trigger == Trigger.TURN_START for t in tokens)
    assert any(t.effect_type == EffectType.REFRESH_ECHO_FORM for t in tokens)


def test_echo_form_power_saves_use_after_uncopyable_attack():
    uncopyable = CardDefinition("uncopyable-attack", 1, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
        card_kind=CardKind.ATTACK, copyable=False)
    grant = PotionDefinition("grant-one-echo", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ECHO_FORM),))
    cards = {**CARDS, uncopyable.key: uncopyable}
    state = new_game(deck=(), cards=cards, potions=(grant,), enemy_attack=0)
    ready = step(step(state, UsePotion(0)), EndTurn())
    ready.hand = [uncopyable.key, "BGStrike_R"]

    after_uncopyable = step(ready, PlayCard(0))
    assert after_uncopyable.echo_form_uses == 1
    assert after_uncopyable.enemy_hp == ready.enemy_hp - 1
    after_strike = step(after_uncopyable, PlayCard(0))
    assert after_strike.echo_form_uses == 0
    assert after_strike.enemy_hp == ready.enemy_hp - 3
