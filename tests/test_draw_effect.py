import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      Resource, Target)


def test_draw_effect_moves_cards_from_draw_pile_into_hand():
    draw = CardDefinition("draw", 0, (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),))
    filler = CardDefinition("filler", 0, ())
    state = new_game(deck=("draw", "filler", "filler"),
                     cards={"draw": draw, "filler": filler}, hand_size=1)
    state.hand = ["draw"]
    state.draw_pile = ["filler", "filler"]
    result = step(state, PlayCard(0))
    assert result.hand == ["filler", "filler"]
    assert result.draw_pile == []
    assert result.discard_pile == ["draw"]


def test_draw_effect_encodes_draw_pile_resource_and_count():
    draw = CardDefinition("draw", 0, (Effect(EffectType.DRAW_CARDS, 2, Target.SELF),))
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(draw))
