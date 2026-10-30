from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, ECHO_FORM
from spire_rl.game.content.board_game.powers import ECHO_FORM as ECHO_FORM_POWER


def test_echo_form_card_applies_power_from_next_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [ECHO_FORM.key]
    played = step(state, PlayCard(0))
    assert played.energy == 0
    assert played.power_stacks[ECHO_FORM_POWER.key] == 1
    assert played.echo_form_uses == 0
    assert played.active_powers == [ECHO_FORM.key]
    ready = step(played, EndTurn())
    assert ready.echo_form_uses == 1
    ready.hand = ["BGStrike_B"]
    attacked = step(ready, PlayCard(0))
    assert attacked.enemy_hp == 8
    assert attacked.echo_form_uses == 0


def test_echo_form_upgrade_removes_ethereal():
    assert CARDS[ECHO_FORM.key] is ECHO_FORM
    assert CARDS[ECHO_FORM.upgrade.key] is ECHO_FORM.upgrade
    assert ECHO_FORM.ethereal and not ECHO_FORM.upgrade.ethereal
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [ECHO_FORM.key, ECHO_FORM.upgrade.key]
    next_turn = step(state, EndTurn())
    assert ECHO_FORM.key in next_turn.exhaust_pile
    assert ECHO_FORM.upgrade.key in next_turn.hand + next_turn.discard_pile


def test_echo_form_encoder_includes_power_and_ethereal_upgrade_change():
    tokens = mechanic_tokens(ECHO_FORM)
    assert any(t.effect_type == EffectType.GAIN_ECHO_FORM for t in tokens)
    assert any(t.kind == 9 for t in tokens)
    assert not any(t.kind == 9 for t in mechanic_tokens(ECHO_FORM.upgrade))


def test_echo_form_ignores_power_card_and_saves_copy_for_next_attack():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [ECHO_FORM.key]
    ready = step(step(state, PlayCard(0)), EndTurn())
    ready.hand = ["BGCapacitor", "BGStrike_B"]

    after_power = step(ready, PlayCard(0))
    assert after_power.echo_form_uses == 1
    assert after_power.orb_slots == ready.orb_slots + 2
    after_attack = step(after_power, PlayCard(0))
    assert after_attack.echo_form_uses == 0
    assert after_attack.enemy_hp == ready.enemy_hp - 2
