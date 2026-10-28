import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BLOOD_FOR_BLOOD, CARDS
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("card,loss_cost", (
    (BLOOD_FOR_BLOOD, 1), (BLOOD_FOR_BLOOD.upgrade, 0),
))
def test_blood_for_blood_cost_and_damage_after_hp_loss(card, loss_cost):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10, enemy_attack=0)
    assert state.energy == 3
    fresh = step(state, PlayCard(0))
    assert (fresh.energy, fresh.enemy_hp) == (0, 6)

    hurt = state.clone()
    _resolve(hurt, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    hurt.energy = loss_cost
    assert PlayCard(0) in legal_actions(hurt)
    after = step(hurt, PlayCard(0))
    assert (after.energy, after.enemy_hp) == (0, 6)
    assert after.discard_pile == [card.key]


def test_blood_for_blood_registered_and_encodes_cost_change():
    assert CARDS[BLOOD_FOR_BLOOD.key] is BLOOD_FOR_BLOOD
    assert CARDS[BLOOD_FOR_BLOOD.upgrade.key] is BLOOD_FOR_BLOOD.upgrade
    for card, cost in ((BLOOD_FOR_BLOOD, 1), (BLOOD_FOR_BLOOD.upgrade, 0)):
        assert card.kind == CardKind.ATTACK
        tokens = mechanic_tokens(card)
        assert any(token.kind == 41 and token.resource == Resource.PLAYER_HP_LOST_THIS_COMBAT and
                   token.amount == math.log1p(cost) for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.resource == Resource.ENEMY_HP
                   and token.amount == math.log1p(4) for token in tokens)


def test_source_blood_for_blood_uses_hp_loss_history_after_healing():
    state = new_game(deck=(BLOOD_FOR_BLOOD.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10, enemy_attack=0)
    state.block = 1
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER))
    state.energy = 1
    assert PlayCard(0) not in legal_actions(state)

    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    _resolve(state, Effect(EffectType.HEAL, 1, Target.SELF))
    assert state.player_hp == state.player_max_hp
    assert PlayCard(0) in legal_actions(state)
    result = step(state, PlayCard(0))
    assert (result.energy, result.enemy_hp) == (0, 6)
