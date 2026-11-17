import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, EnemyDefinition, PlayCard,
                           PotionDefinition, PowerDefinition, ReplayCard,
                           Resource, Target, Trigger, TriggeredEffect,
                           UsePotion, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.powers import BURST, DOUBLE_ATTACK


ECHO = PowerDefinition("test-echo-form", (
    Effect(EffectType.GAIN_ECHO_FORM, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.REFRESH_ECHO_FORM, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
GRANT_ECHO = PotionDefinition("grant-echo", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ECHO),
))


def test_echo_form_starts_next_turn_and_replays_first_attack_or_skill():
    state = new_game(deck=(), cards=CARDS, potions=(GRANT_ECHO,), enemy_attack=0)
    state.hand = ["BGStrike_R"]
    applied = step(state, UsePotion(0))
    assert (applied.echo_form_stacks, applied.echo_form_uses) == (1, 0)
    first_turn = step(applied, PlayCard(0))
    assert first_turn.enemy_hp == state.enemy_hp - 1
    next_turn = step(first_turn, EndTurn())
    assert next_turn.echo_form_uses == 1
    next_turn.hand = ["BGDefend_G", "BGStrike_R"]
    copied_skill = step(next_turn, PlayCard(0))
    assert copied_skill.pending_skill_replay == "BGDefend_G"
    assert copied_skill.echo_form_uses == 0
    resolved = step(copied_skill, ReplayCard())
    assert resolved.block == 2
    attack = step(resolved, PlayCard(0))
    assert attack.enemy_hp == first_turn.enemy_hp - 1


def test_echo_form_waits_while_double_attack_has_priority():
    double = PotionDefinition("grant-double", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(GRANT_ECHO, double),
                     enemy_attack=0)
    ready = step(step(state, UsePotion(0)), EndTurn())
    ready.hand = ["BGStrike_R", "BGStrike_R"]
    pending = step(ready, UsePotion(0))
    doubled = step(pending, PlayCard(0))
    assert (doubled.enemy_hp, doubled.echo_form_uses, doubled.attack_replays) == (28, 1, 0)
    echoed = step(doubled, PlayCard(0))
    assert (echoed.enemy_hp, echoed.echo_form_uses) == (26, 0)


def test_echo_form_waits_while_burst_has_priority():
    burst = PotionDefinition("grant-burst", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST),
    ))
    state = new_game(deck=(), cards=CARDS, potions=(GRANT_ECHO, burst),
                     enemy_attack=0)
    ready = step(step(state, UsePotion(0)), EndTurn())
    ready.hand = ["BGDefend_G", "BGDefend_G"]
    pending = step(ready, UsePotion(0))
    first = step(pending, PlayCard(0))
    assert first.echo_form_uses == 1
    first = step(first, ReplayCard())
    second = step(first, PlayCard(0))
    assert second.echo_form_uses == 0
    second = step(second, ReplayCard())
    assert second.block == 4


def test_echo_form_attack_replay_chooses_surviving_target_after_copy():
    state = new_game(deck=(), cards=CARDS, potions=(GRANT_ECHO,),
                     enemies=(EnemyDefinition("survivor", 5, 0),
                              EnemyDefinition("victim", 1, 0)))
    ready = step(step(state, UsePotion(0)), EndTurn())
    ready.hand = ["BGStrike_R"]
    copy = step(ready, PlayCard(0, enemy_index=1))
    assert copy.echo_form_uses == 0
    assert legal_actions(copy) == (ReplayCard(enemy_index=0),)
    original = step(copy, ReplayCard(enemy_index=0))
    assert (original.enemy_hp, original.enemy_members[1].hp) == (4, 0)


def test_echo_form_encoder_marks_persistent_stacks_and_turn_refresh():
    tokens = mechanic_tokens(ECHO)
    assert any(t.effect_type == EffectType.GAIN_ECHO_FORM
               and t.resource == Resource.ECHO_FORM_USES for t in tokens)
    assert any(t.trigger == Trigger.TURN_START for t in tokens)
    assert any(t.effect_type == EffectType.REFRESH_ECHO_FORM for t in tokens)
    with pytest.raises(ValueError, match="positive self-targeted"):
        Effect(EffectType.GAIN_ECHO_FORM, 0, Target.SELF)
