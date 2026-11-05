"""Wraith Form renews a one-HP cap before its final expiry tick."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import (INVINCIBLE_PLAYER, POWERS,
                                                     WRAITH_FORM)
from spire_rl.game.content.board_game.cards import CARDS, WRAITH_FORM as WRAITH_CARD


SOURCE = CardDefinition("test_wraith_source", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INVINCIBLE_PLAYER),
    Effect(EffectType.APPLY_TIMED_POWER, 2, Target.SELF, power=WRAITH_FORM),
), power=True)


def test_wraith_form_power_caps_two_rounds_then_expires():
    state = new_game(deck=(), cards={SOURCE.key: SOURCE}, player_hp=10,
                     enemy_hp=20, enemy_attack=5)
    state.hand = [SOURCE.key]
    played = step(state, PlayCard(0))
    assert played.player_hp_loss_cap_remaining == 1
    assert played.timed_power_instances[0][1] == 2
    second_round = step(played, EndTurn())
    assert (second_round.player_hp, second_round.player_hp_loss_cap_remaining) == (9, 1)
    assert second_round.timed_power_instances[0][1] == 1
    third_round = step(second_round, EndTurn())
    assert third_round.player_hp == 8
    assert third_round.player_hp_loss_cap_remaining is None
    assert third_round.exhaust_pile == [SOURCE.key]
    assert third_round.powers_played_this_combat == 0
    unprotected = step(third_round, EndTurn())
    assert unprotected.player_hp == 3


def test_wraith_form_power_registry_and_expiry_encoding():
    assert POWERS[WRAITH_FORM.key] is WRAITH_FORM
    tokens = mechanic_tokens(WRAITH_FORM)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
    assert any(token.effect_type == EffectType.SET_HP_LOSS_CAP for token in tokens)
    assert any(token.kind == 105 and token.trigger == Trigger.TURN_START_AFTER_DRAW
               and token.resource == Resource.TURN_NUMBER for token in tokens)
    assert any(token.kind == 96 and token.resource == Resource.EXHAUST_PILE_CARDS
               for token in tokens)


def test_overlapping_wraith_form_instances_expire_independently():
    state = new_game(deck=(), cards=CARDS, player_hp=20,
                     enemy_hp=30, enemy_attack=3)
    state.hand = [WRAITH_CARD.key]
    first = step(state, PlayCard(0))
    second_round = step(first, EndTurn())
    second_round.hand = [WRAITH_CARD.upgrade.key]
    both = step(second_round, PlayCard(0))
    assert len(both.timed_power_instances) == 2
    assert both.powers_played_this_combat == 2

    first_expired = step(both, EndTurn())
    assert first_expired.active_powers == [WRAITH_CARD.upgrade.key]
    assert first_expired.exhaust_pile == [WRAITH_CARD.key]
    assert first_expired.powers_played_this_combat == 1
    assert first_expired.player_hp_loss_cap_remaining == 1

    still_active = step(first_expired, EndTurn())
    assert still_active.active_powers == [WRAITH_CARD.upgrade.key]
    last_expired = step(still_active, EndTurn())
    assert last_expired.active_powers == []
    assert last_expired.exhaust_pile == [WRAITH_CARD.key,
                                         WRAITH_CARD.upgrade.key]
    assert last_expired.powers_played_this_combat == 0
