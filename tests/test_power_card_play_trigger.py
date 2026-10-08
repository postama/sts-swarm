from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           RelicDefinition, Target, Trigger, TriggeredEffect,
                           new_game, step)


POWER_CARD = CardDefinition("test-power-card", 0, (
    Effect(EffectType.DOUBLE_BLOCK, 0, Target.SELF),), power=True)
ATTACK_CARD = CardDefinition("test-attack-card", 0, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),))
RELIC = RelicDefinition("test-power-card-relic", (
    TriggeredEffect(Trigger.POWER_CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
))


def test_power_card_trigger_resolves_before_card_effects():
    cards = {card.key: card for card in (POWER_CARD, ATTACK_CARD)}
    state = new_game(deck=(POWER_CARD.key, ATTACK_CARD.key), cards=cards,
                     hand_size=2, relics=(RELIC,))
    power_choice = PlayCard(state.hand.index(POWER_CARD.key))
    after_power = step(state, power_choice)
    assert after_power.block == 2
    attack_choice = PlayCard(after_power.hand.index(ATTACK_CARD.key))
    after_attack = step(after_power, attack_choice)
    assert after_attack.block == 2


def test_power_card_trigger_is_encoded():
    assert any(token.trigger == Trigger.POWER_CARD_PLAYED
               for token in mechanic_tokens(RELIC))
