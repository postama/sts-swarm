"""A source zero-hit attack spends status tokens and reaches Spiker's reaction."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect,
                           EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.definitions import DamageKind
from spire_rl.game.content.board_game.powers import SPIKER
from spire_rl.game.content.board_game.orbs import FROST


ZERO_HIT = CardDefinition("zero_hit_fixture", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
           x_repeat_per_energy=1, zero_hit_attack_status=True),
), card_kind=CardKind.ATTACK)
SPIKER_ENEMY = EnemyDefinition("zero_hit_spiker_fixture", 10, 0,
                               prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                         Target.ENEMY, power=SPIKER),))


def test_zero_hit_attack_procs_status_and_spiker_without_damage():
    state = new_game(deck=(), cards={ZERO_HIT.key: ZERO_HIT},
                     enemy=SPIKER_ENEMY, player_hp=20)
    state.hand = [ZERO_HIT.key]
    state.player_weak = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0, x_energy=0))
    assert (result.enemy_hp, result.player_hp) == (10, 19)
    assert (result.player_weak, result.enemy_vulnerable) == (0, 0)
    tokens = mechanic_tokens(ZERO_HIT)
    assert {token.resource for token in tokens if token.kind == 184} == {
        Resource.PLAYER_WEAK, Resource.ENEMY_VULNERABLE}
    assert all(token.damage_kind == DamageKind.ZERO_HIT_STATUS_ONLY
               for token in tokens if token.kind == 184)


def test_zero_hit_marker_requires_variable_hit_count():
    with pytest.raises(ValueError, match="variable damage hits"):
        Effect(EffectType.DEAL_DAMAGE, 0, Target.ENEMY,
               zero_hit_attack_status=True)


def test_zero_hit_area_attack_reaches_single_enemy():
    area = CardDefinition("zero_hit_area_fixture", 1, (
        Effect(EffectType.DEAL_DAMAGE_PER_ORB, 2, Target.ALL_ENEMIES,
               orb=FROST, zero_hit_attack_status=True),
    ), card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={area.key: area},
                     enemy=SPIKER_ENEMY, player_hp=20)
    state.hand = [area.key]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_hp) == (10, 19)


def test_zero_resource_hit_attack_still_triggers_status_and_spiker():
    card = CardDefinition("zero_resource_hit_fixture", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
               repeat_resource=Resource.MIRACLES, zero_hit_attack_status=True),
    ), card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={card.key: card},
                     enemy=SPIKER_ENEMY, player_hp=20)
    state.hand = [card.key]
    state.player_weak = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_hp) == (10, 19)
    assert (result.player_weak, result.enemy_vulnerable) == (0, 0)
    assert {token.resource for token in mechanic_tokens(card)
            if token.kind == 184} == {
                Resource.PLAYER_WEAK, Resource.ENEMY_VULNERABLE}
