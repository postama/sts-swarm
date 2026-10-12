from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)
from spire_rl.game.definitions import DamageKind


END_TURN_COUNTDOWN = PowerDefinition("end_turn_countdown", (), (
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 3, Target.ALL_ENEMIES,
               damage_kind=DamageKind.THORNS),
    )),
), exhaust_source_on_expiry=True, timed_trigger_on_expiry_only=True)
CARD = CardDefinition("countdown_card", 0, (
    Effect(EffectType.APPLY_TIMED_POWER, 2, Target.SELF,
           power=END_TURN_COUNTDOWN),
), power=True)


def test_end_turn_countdown_ticks_before_end_turn_cards_and_expires():
    state = new_game(deck=(), cards={CARD.key: CARD}, enemy_hp=20,
                     enemy_attack=0)
    state.hand = [CARD.key]
    state = step(state, PlayCard(0))
    assert state.active_powers == [CARD.key]
    state = step(state, EndTurn())
    assert (state.enemy_hp, state.timed_power_instances[0][1]) == (20, 1)
    state = step(state, EndTurn())
    assert (state.enemy_hp, state.timed_power_instances) == (17, [])
    assert state.exhaust_pile == [CARD.key]
    assert any(token.kind == 111 and token.trigger == Trigger.END_TURN_BEFORE_CARDS
               for token in mechanic_tokens(CARD))
