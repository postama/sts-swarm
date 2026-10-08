import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, OrbDefinition, PlayCard,
                           Resource, Target, new_game, step)


DRAW = CardDefinition("draw-orb-types", 0, (
    Effect(EffectType.DRAW_PER_ORB_TYPE, 1, Target.SELF),
))
FILLER = CardDefinition("orb-type-filler", 0, ())
FROST = OrbDefinition("orb-type-frost", (), ())
LIGHTNING = OrbDefinition("orb-type-lightning", (), ())


@pytest.mark.parametrize("orbs,count", [([], 0), ([FROST, FROST], 1),
                                       ([FROST, LIGHTNING, FROST], 2)])
def test_draw_counts_distinct_orb_types(orbs, count):
    cards = {card.key: card for card in (DRAW, FILLER)}
    state = new_game(deck=(DRAW.key, FILLER.key), cards=cards, hand_size=2,
                     orb_slots=3)
    state.hand = [DRAW.key]
    state.orbs = list(orbs)
    state.draw_pile = [FILLER.key] * 3
    result = step(state, PlayCard(0))
    assert result.hand == [FILLER.key] * count
    assert len(result.draw_pile) == 3 - count


def test_orb_type_draw_is_typed_for_encoder():
    token = next(t for t in mechanic_tokens(DRAW) if t.effect_type)
    assert token.effect_type == EffectType.DRAW_PER_ORB_TYPE
    assert token.resource == Resource.ORBS_IN_PLAY
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(DRAW).shape == (16,)
    with pytest.raises(ValueError, match="Orb-type draw"):
        Effect(EffectType.DRAW_PER_ORB_TYPE, 1, Target.ENEMY)
