from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, PowerDefinition, Target, Trigger,
                           TriggeredEffect, new_game, step)


POWER = PowerDefinition("pre-end-turn", (), triggered_effects=(
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    )),
))
GRANT = CardDefinition("grant-pre-end-turn", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), power=True)
VULNERABLE_AT_END = CardDefinition("vulnerable-at-end", 0, (), playable=False,
                                   card_kind=CardKind.STATUS, end_turn_effects=(
                                       Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),
                                   ))


def test_pre_card_end_turn_trigger_precedes_card_end_turn_effects():
    cards = {card.key: card for card in (GRANT, VULNERABLE_AT_END)}
    state = new_game(deck=(), cards=cards, enemy_hp=10, enemy_attack=0)
    state.hand = [GRANT.key]
    powered = step(state, PlayCard(0))
    powered.hand = [VULNERABLE_AT_END.key]
    after = step(powered, EndTurn())
    assert after.enemy_hp == 8
    assert after.enemy_vulnerable == 1
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS
               for token in mechanic_tokens(POWER))
