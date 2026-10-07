import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, PlayCard, Target, new_game, step


STATUS = CardDefinition("status", 0, (), playable=False)
GENERATE = CardDefinition("generate", 0, (
    Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=STATUS),))
DRAW = CardDefinition("draw", 0, (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))


def test_generated_card_is_next_drawn_and_is_registered_in_cloned_state():
    state = new_game(deck=("generate", "draw"), cards={"generate": GENERATE, "draw": DRAW},
                     hand_size=2)
    generated = step(state, PlayCard(state.hand.index("generate")))
    assert generated.draw_pile[-1] == "status"
    assert generated.cards["status"] is STATUS
    drawn = step(generated, PlayCard(generated.hand.index("draw")))
    assert drawn.hand == ["status"]
    assert state.draw_pile == []
    assert "status" not in state.cards


def test_draw_top_effect_encodes_generated_card_and_validates_target():
    tokens = mechanic_tokens(GENERATE)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP for token in tokens)
    assert any(token.kind == 12 for token in tokens)
    assert Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=STATUS).target == Target.PLAYER
    with pytest.raises(ValueError):
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.ENEMY, card=STATUS)
