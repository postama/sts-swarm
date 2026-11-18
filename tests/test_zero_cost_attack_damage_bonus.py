import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseScryDiscards,
                           Effect, EffectType,
                           PlayCard, RelicDefinition, Resource, Target, UseShiv,
                           new_game, step)


BONUS = RelicDefinition("zero-cost-bonus", (), passive_effects=(
    Effect(EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS, 1, Target.SELF),
))
ZERO = CardDefinition("zero", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
                      card_kind=CardKind.ATTACK)
ONE = CardDefinition("one", 1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
                     card_kind=CardKind.ATTACK)
X_COST = CardDefinition("x", -1, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),),
                        card_kind=CardKind.ATTACK)


@pytest.mark.parametrize("card,free,expected", (
    (ZERO, False, 3), (ONE, False, 2), (ONE, True, 3),
    (X_COST, False, 2), (X_COST, True, 2),
))
def test_bonus_uses_actual_non_x_attack_cost(card, free, expected):
    state = new_game(deck=(), cards={card.key: card}, relics=(BONUS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    if free:
        state.free_hand_indices.add(0)
    after = step(state, PlayCard(0, x_energy=0 if card.cost == -1 else None))
    assert after.enemy_hp == 20 - expected
    assert after.zero_cost_attack_damage_bonus == 1
    assert after.current_play_cost is None
    assert state.enemy_hp == 20


def test_bonus_applies_to_shiv_virtual_attack():
    state = new_game(deck=(), relics=(BONUS,), enemy_hp=20, enemy_attack=0)
    state.shivs = 1
    after = step(state, UseShiv())
    assert after.enemy_hp == 18


def test_bonus_applies_to_each_hit_and_stacks_with_strength():
    double = CardDefinition("double", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    ), card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={double.key: double}, relics=(BONUS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [double.key]
    state.player_strength = 1
    assert step(state, PlayCard(0)).enemy_hp == 14


def test_bonus_preserves_card_cost_and_attack_type_in_encoder():
    token = next(token for token in mechanic_tokens(BONUS) if token.effect_type)
    assert token.effect_type == EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS
    assert token.resource == Resource.CARD_COST
    assert token.card_kind == CardKind.ATTACK
    assert token.amount == math.log1p(1)
    with pytest.raises(ValueError, match="zero-cost Attack bonus"):
        Effect(EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS, 0, Target.SELF)


@pytest.mark.parametrize("free,damage", [(False, 2), (True, 3)])
def test_resumed_damage_uses_the_cost_paid_before_the_choice(free, damage):
    attack = CardDefinition("inspect-then-attack", 1, (
        Effect(EffectType.SCRY, 1, Target.SELF),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ), card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={attack.key: attack}, relics=(BONUS,),
                     enemy_hp=20, enemy_attack=0)
    state.hand = [attack.key]
    state.draw_pile = [attack.key]
    state.free_hand_indices = {0} if free else set()

    pending = step(state, PlayCard(0))
    assert pending.enemy_hp == 20
    assert pending.energy == state.energy - (0 if free else 1)
    resolved = step(pending, ChooseScryDiscards(()))
    assert resolved.enemy_hp == 20 - damage
    assert resolved.current_play_cost is None
