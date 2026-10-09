from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard,
                           PowerDefinition, Target, legal_actions, new_game, step)


POWER = PowerDefinition("test-blocking-power", (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
CARD = CardDefinition("blocked-when-powered", 0, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), blocked_by_power=POWER)


def test_card_becomes_unplayable_while_its_power_is_active():
    state = new_game(deck=(), cards={CARD.key: CARD})
    state.hand = [CARD.key, CARD.key]
    assert PlayCard(0) in legal_actions(state)
    played = step(state, PlayCard(0))
    assert PlayCard(0) not in legal_actions(played)
    assert played.hand == [CARD.key]


def test_power_blocking_condition_is_encoded():
    tokens = mechanic_tokens(CARD)
    assert any(t.kind == 33 for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK for t in tokens) == 2
