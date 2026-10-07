import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, Resource, Target, Trigger, new_game


DRAW_EXHAUST = CardDefinition("draw-exhaust", 1, (), on_draw_effects=(
    Effect(EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY, 1, Target.SELF),))


def test_on_draw_exhaust_spends_energy_and_moves_only_one_copy():
    state = new_game(deck=(DRAW_EXHAUST.key, DRAW_EXHAUST.key),
                     cards={DRAW_EXHAUST.key: DRAW_EXHAUST}, hand_size=2,
                     max_energy=1, enemy_attack=0)
    assert state.energy == 0
    assert state.hand == [DRAW_EXHAUST.key]
    assert state.exhaust_pile == [DRAW_EXHAUST.key]


def test_on_draw_timing_and_cost_are_encoded():
    tokens = mechanic_tokens(DRAW_EXHAUST)
    assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
    assert any(token.effect_type == EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY
               and token.amount > 0 and token.resource == Resource.ENERGY
               for token in tokens)
    with pytest.raises(ValueError):
        Effect(EffectType.EXHAUST_DRAWN_CARD_IF_ENERGY, 1, Target.ENEMY)
