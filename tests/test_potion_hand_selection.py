import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, IllegalAction,
                           PotionDefinition, Resource, Target, UsePotion, legal_actions,
                           new_game, step)


FILLER = CardDefinition("potion-choice-filler", 0, ())
POTION = PotionDefinition("choice-potion", (
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 2, Target.SELF),
))


def test_potion_exhausts_selected_cards_and_is_consumed():
    state = new_game(deck=(FILLER.key,) * 3, cards={FILLER.key: FILLER},
                     hand_size=3, potions=(POTION,))
    assert UsePotion(0, (0, 2)) in legal_actions(state)
    assert UsePotion(0, (0, 1, 2)) not in legal_actions(state)
    result = step(state, UsePotion(0, (0, 2)))
    assert len(result.hand) == 1
    assert len(result.exhaust_pile) == 2
    assert result.potions == []
    assert len(state.hand) == 3
    with pytest.raises(IllegalAction):
        step(result, UsePotion(0))


def test_potion_choice_limit_is_encoded():
    assert any(token.effect_type == EffectType.EXHAUST_CHOSEN_CARDS
               and token.resource == Resource.HAND_CARDS
               and token.amount > 0 for token in mechanic_tokens(POTION))
    with pytest.raises(ValueError):
        PotionDefinition("bad-order", (
            Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
            Effect(EffectType.EXHAUST_CHOSEN_CARDS, 2, Target.SELF),
        ))
