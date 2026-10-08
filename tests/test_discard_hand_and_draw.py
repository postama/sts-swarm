import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, Resource, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


GAMBLE = CardDefinition("gamble", 0, (
    Effect(EffectType.DISCARD_HAND_AND_DRAW, 0, Target.SELF),
))
FILLER = CardDefinition("filler", 0, ())


def test_discard_hand_and_draw_uses_cards_remaining_after_play():
    state = new_game(deck=(GAMBLE.key, *([FILLER.key] * 5)),
                     cards={GAMBLE.key: GAMBLE, FILLER.key: FILLER}, hand_size=1)
    state.hand = [GAMBLE.key, FILLER.key, FILLER.key]
    state.draw_pile = [FILLER.key] * 3
    state.discard_pile = []
    result = step(state, PlayCard(0))
    assert result.hand == [FILLER.key, FILLER.key]
    assert result.discard_pile == [FILLER.key, FILLER.key, GAMBLE.key]
    assert len(result.draw_pile) == 1


def test_discard_hand_and_draw_encoder_and_validation():
    token = next(t for t in mechanic_tokens(GAMBLE)
                 if t.effect_type == EffectType.DISCARD_HAND_AND_DRAW)
    assert token.resource == Resource.HAND_CARDS
    with pytest.raises(ValueError, match="zero amount"):
        Effect(EffectType.DISCARD_HAND_AND_DRAW, 1, Target.SELF)
    with pytest.raises(ValueError, match="self target"):
        Effect(EffectType.DISCARD_HAND_AND_DRAW, 0, Target.ENEMY)
