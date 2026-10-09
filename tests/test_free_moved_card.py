import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           PotionDefinition, Resource, Target, UsePotion,
                           legal_actions, new_game, step)


RETURN_FREE = PotionDefinition(
    "return-free",
    (Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF,
            make_moved_card_free=True),),
)
COSTLY = CardDefinition("costly", 2,
                        (Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
                        retain=True)
OTHER = CardDefinition("other", 0, ())


def test_returned_card_is_free_after_hand_index_shifts():
    state = new_game(deck=(), cards={COSTLY.key: COSTLY, OTHER.key: OTHER},
                     potions=(RETURN_FREE,), enemy_hp=10, enemy_attack=0)
    state.hand = [OTHER.key]
    state.discard_pile = [COSTLY.key]
    state.energy = 0
    returned = step(state, UsePotion(0, discard_index=0))
    assert returned.hand == [OTHER.key, COSTLY.key]
    assert returned.free_hand_indices == {1}
    shifted = step(returned, PlayCard(0))
    assert shifted.free_hand_indices == {0}
    played = step(shifted, PlayCard(0))
    assert (played.energy, played.enemy_hp) == (0, 9)
    assert played.free_hand_indices == set()
    assert COSTLY.cost == 2


def test_free_cost_expires_on_turn_end_for_retained_card():
    state = new_game(deck=(), cards={COSTLY.key: COSTLY},
                     potions=(RETURN_FREE,), enemy_attack=0)
    state.discard_pile = [COSTLY.key]
    returned = step(state, UsePotion(0, discard_index=0))
    retained = step(returned, EndTurn())
    assert retained.hand == [COSTLY.key]
    assert retained.free_hand_indices == set()
    retained.energy = 1
    assert PlayCard(0) not in legal_actions(retained)


def test_free_x_card_uses_zero_x_energy():
    x_card = CardDefinition("x-card", -1,
                            (Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
                                    x_amount_per_energy=1),))
    state = new_game(deck=(), cards={x_card.key: x_card},
                     potions=(RETURN_FREE,), enemy_attack=0)
    state.discard_pile = [x_card.key]
    state.energy = 0
    returned = step(state, UsePotion(0, discard_index=0))
    assert PlayCard(0, x_energy=0) in legal_actions(returned)
    played = step(returned, PlayCard(0, x_energy=0))
    assert (played.energy, played.block) == (0, 1)


def test_free_return_is_typed_model_input_and_validated():
    token = next(token for token in mechanic_tokens(RETURN_FREE)
                 if token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND)
    assert token.resource == Resource.DISCARD_PILE_CARDS
    assert token.moved_card_cost_zero == 1
    assert SemanticEntityEncoder()(RETURN_FREE).shape == (64,)
    with pytest.raises(ValueError, match="free moved card"):
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF, make_moved_card_free=True)
