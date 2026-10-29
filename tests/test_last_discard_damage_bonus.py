import pytest
import torch

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Resource, Target


def test_last_discard_cost_zero_adds_base_damage_before_vulnerable():
    attack = CardDefinition("attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               bonus_if_last_discard_cost_zero=2),
    ))
    free = CardDefinition("free", 0, ())
    expensive = CardDefinition("expensive", 1, ())
    cards = {card.key: card for card in (attack, free, expensive)}
    state = new_game(deck=(attack.key,), cards=cards, hand_size=1, enemy_hp=20)
    state.enemy_vulnerable = 1
    assert step(state, PlayCard(0)).enemy_hp == 18
    state.discard_pile.append(free.key)
    assert step(state, PlayCard(0)).enemy_hp == 14
    state.discard_pile.append(expensive.key)
    assert step(state, PlayCard(0)).enemy_hp == 18


def test_zero_cost_discard_bonus_is_scalar_model_input():
    card = CardDefinition("clawlike", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               bonus_if_last_discard_cost_zero=2),
    ))
    assert mechanic_tokens(card)[-1].bonus_if_last_discard_cost_zero > 0
    assert mechanic_tokens(card)[-1].resource == Resource.DISCARD_PILE_CARDS
    assert torch.isfinite(SemanticEntityEncoder(embedding_dim=16, layers=1)(card)).all()
    with pytest.raises(ValueError):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               bonus_if_last_discard_cost_zero=2)


def test_discounted_top_discard_keeps_its_printed_nonzero_cost_for_bonus():
    attack = CardDefinition("clawlike-discount-check", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
               bonus_if_last_discard_cost_zero=2),))
    discounted = CardDefinition("discounted-discard", 1, (),
                                cost_reduction_per_power_played=1)
    state = new_game(deck=(attack.key,),
                     cards={attack.key: attack, discounted.key: discounted},
                     hand_size=1, enemy_hp=10)
    state.powers_played_this_combat = 1
    state.discard_pile.append(discounted.key)
    result = step(state, PlayCard(0))
    assert result.enemy_hp == 9
