import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, PlayCard,
                           Resource, Target, new_game, step)


SCALING = CardDefinition("retain-scaling-test", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           bonus_per_retain_in_hand=2),
), retain=True)
RETAIN = CardDefinition("retained-skill-test", 0, (), retain=True,
                        card_kind=CardKind.SKILL)
OTHER = CardDefinition("other-skill-test", 0, (), card_kind=CardKind.SKILL)
CARDS = {card.key: card for card in (SCALING, RETAIN, OTHER)}


@pytest.mark.parametrize(("hand", "damage"), (
    ([SCALING.key], 2),
    ([SCALING.key, OTHER.key], 2),
    ([SCALING.key, RETAIN.key], 4),
    ([SCALING.key, RETAIN.key, RETAIN.key], 6),
))
def test_retain_hand_bonus_counts_only_other_retain_cards(hand, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = hand
    played = step(state, PlayCard(0))
    assert played.enemy_hp == 10 - damage


def test_retain_hand_bonus_encodes_count_and_magnitude():
    tokens = mechanic_tokens(SCALING)
    assert any(token.kind == 82 and token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.HAND_CARDS
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
    assert SemanticEntityEncoder()(SCALING).shape == (64,)
    with pytest.raises(ValueError, match="Retain-hand bonus"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               bonus_per_retain_in_hand=2)
