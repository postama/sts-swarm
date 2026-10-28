import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, PlayCard, Resource,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, MASTERFUL_STAB
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("card,damage,lost_hp_cost", (
    (MASTERFUL_STAB, 2, 2), (MASTERFUL_STAB.upgrade, 3, 1),
))
def test_masterful_stab_damage_and_cost_after_hp_loss(card, damage, lost_hp_cost):
    fresh = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                     enemy_hp=10, enemy_attack=0)
    played_fresh = step(fresh, PlayCard(0))
    assert (played_fresh.energy, played_fresh.enemy_hp) == (fresh.energy, 10 - damage)

    hurt = fresh.clone()
    _resolve(hurt, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    assert hurt.player_lost_hp_this_combat
    hurt.energy = lost_hp_cost - 1
    assert PlayCard(0) not in legal_actions(hurt)
    hurt.energy = lost_hp_cost
    played_hurt = step(hurt, PlayCard(0))
    assert (played_hurt.energy, played_hurt.enemy_hp) == (0, 10 - damage)


def test_masterful_stab_registered_and_encodes_hp_loss_cost():
    assert CARDS[MASTERFUL_STAB.key] is MASTERFUL_STAB
    assert CARDS[MASTERFUL_STAB.upgrade.key] is MASTERFUL_STAB.upgrade
    for card, cost in ((MASTERFUL_STAB, 2), (MASTERFUL_STAB.upgrade, 1)):
        assert card.kind == CardKind.ATTACK
        tokens = mechanic_tokens(card)
        assert any(token.kind == 41 and token.resource == Resource.PLAYER_HP_LOST_THIS_COMBAT and
                   token.amount == math.log1p(cost) for token in tokens)


@pytest.mark.parametrize("card,cost", (
    (MASTERFUL_STAB, 2), (MASTERFUL_STAB.upgrade, 1),
))
def test_masterful_stab_cost_distinguishes_blocked_damage_from_hp_loss(card, cost):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                     player_hp=10, enemy_hp=10, enemy_attack=0)
    state.energy = 0
    state.block = 2
    blocked = state.clone()
    _resolve(blocked, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER))
    assert (blocked.player_hp, blocked.block) == (10, 0)
    assert not blocked.player_lost_hp_this_combat
    assert PlayCard(0) in legal_actions(blocked)

    wounded = state.clone()
    wounded.block = 1
    _resolve(wounded, Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER))
    assert (wounded.player_hp, wounded.block) == (9, 0)
    assert wounded.player_lost_hp_this_combat
    assert PlayCard(0) not in legal_actions(wounded)
    wounded.energy = cost
    assert PlayCard(0) in legal_actions(wounded)


@pytest.mark.parametrize("card,cost", (
    (MASTERFUL_STAB, 2), (MASTERFUL_STAB.upgrade, 1),
))
def test_masterful_stab_cost_remembers_hp_loss_after_full_heal(card, cost):
    state = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                     player_hp=10, enemy_hp=10, enemy_attack=0)
    _resolve(state, Effect(EffectType.LOSE_HP, 1, Target.SELF))
    _resolve(state, Effect(EffectType.HEAL, 1, Target.SELF))
    assert state.player_hp == state.player_max_hp == 10
    assert state.player_lost_hp_this_combat
    state.energy = cost - 1
    assert PlayCard(0) not in legal_actions(state)
    state.energy = cost
    assert PlayCard(0) in legal_actions(state)
