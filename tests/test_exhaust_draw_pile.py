import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


TRIGGERED = CardDefinition("draw-exhaust-triggered", 0, (), on_exhaust_effects=(
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
))
PURGED = CardDefinition("draw-exhaust-purged", 0, (), purge_on_exhaust=True)
EXHAUST = CardDefinition("exhaust-draw", 0, (
    Effect(EffectType.EXHAUST_DRAW_PILE, 0, Target.SELF),
))


def test_draw_pile_exhaust_fires_each_cards_exhaust_effect():
    cards = {card.key: card for card in (TRIGGERED, PURGED, EXHAUST)}
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [EXHAUST.key]
    state.draw_pile = [TRIGGERED.key, PURGED.key]
    result = step(state, PlayCard(0))
    assert result.draw_pile == []
    assert result.exhaust_pile == [TRIGGERED.key]
    assert result.block == 1
    assert state.draw_pile == [TRIGGERED.key, PURGED.key]


def test_draw_pile_exhaust_encoder_and_validation():
    tokens = mechanic_tokens(EXHAUST)
    assert any(t.effect_type == EffectType.EXHAUST_DRAW_PILE
               and t.resource == Resource.DRAW_PILE_CARDS for t in tokens)
    with pytest.raises(ValueError, match="zero amount"):
        Effect(EffectType.EXHAUST_DRAW_PILE, 1, Target.SELF)
