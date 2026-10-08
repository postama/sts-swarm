import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, RelicDefinition,
                           Resource, Target, UseRelic, new_game, step)


FILLER = CardDefinition("exhaust-draw-filler", 0, ())
RELIC = RelicDefinition("exhaust-draw-relic", (), active_effects=(
    Effect(EffectType.DRAW_PER_EXHAUST_CARD, 1, Target.SELF),
), active_uses_per_combat=1)


def test_active_draw_scales_with_exhaust_pile_size():
    for count in (0, 2):
        state = new_game(deck=(FILLER.key,) * 3, cards={FILLER.key: FILLER},
                         hand_size=1, relics=(RELIC,))
        state.hand = []
        state.draw_pile = [FILLER.key] * 3
        state.exhaust_pile = [FILLER.key] * count
        result = step(state, UseRelic(0))
        assert len(result.hand) == count
        assert len(result.draw_pile) == 3 - count


def test_exhaust_pile_draw_is_typed_model_input():
    tokens = mechanic_tokens(RELIC)
    assert any(token.effect_type == EffectType.DRAW_PER_EXHAUST_CARD
               and token.resource == Resource.EXHAUST_PILE_CARDS
               and token.amount > 0 for token in tokens)
    assert SemanticEntityEncoder()(RELIC).shape == (64,)
    with pytest.raises(ValueError):
        Effect(EffectType.DRAW_PER_EXHAUST_CARD, 1, Target.ENEMY)
