import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, IllegalAction,
                           RelicDefinition, Target, Trigger, UseRelic,
                           legal_actions, new_game, step)


FILLER = CardDefinition("active-relic-filler", 0, ())
RELIC = RelicDefinition("active-exhaust-relic", (), active_effects=(
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 2, Target.SELF),
), active_uses_per_combat=1)


def test_active_relic_exhausts_selected_cards_once_per_combat():
    state = new_game(deck=(FILLER.key,) * 3, cards={FILLER.key: FILLER},
                     hand_size=3, relics=(RELIC,))
    assert UseRelic(0, (0, 2)) in legal_actions(state)
    assert UseRelic(0, (0, 1, 2)) not in legal_actions(state)
    result = step(state, UseRelic(0, (0, 2)))
    assert len(result.hand) == 1
    assert result.exhaust_pile == [FILLER.key, FILLER.key]
    assert result.relic_uses == [1]
    assert state.relic_uses == [0]
    assert not any(isinstance(action, UseRelic) for action in legal_actions(result))
    with pytest.raises(IllegalAction):
        step(result, UseRelic(0))


def test_active_relic_selection_and_use_limit_are_model_inputs():
    tokens = mechanic_tokens(RELIC)
    assert any(token.trigger == Trigger.RELIC_ACTIVATE for token in tokens)
    assert any(token.kind == 29 and token.amount > 0 for token in tokens)
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               and token.amount > 0 for token in tokens)
    assert SemanticEntityEncoder()(RELIC).shape == (64,)
