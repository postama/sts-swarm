import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import BRILLIANCE, CARDS
from spire_rl.game.content.board_game.powers import SPIKER


@pytest.mark.parametrize(("card", "miracles", "damage"), (
    (BRILLIANCE, 0, 0),
    (BRILLIANCE, 3, 6),
    (BRILLIANCE.upgraded(), 3, 9),
))
def test_brilliance_hits_once_per_stored_miracle(card, miracles, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = miracles
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (20 - damage, miracles)


def test_brilliance_counts_miracles_after_cost_payment():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [BRILLIANCE.key]
    state.energy = 0
    state.miracles = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (16, 2)


@pytest.mark.parametrize("card", (BRILLIANCE, BRILLIANCE.upgraded()))
def test_brilliance_zero_miracles_still_spends_attack_status_and_triggers_spiker(card):
    enemy = EnemyDefinition("brilliance-spiker", 10, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                       Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards=CARDS, enemy=enemy, player_hp=20)
    state.hand = [card.key]
    state.player_weak = 1
    state.enemy_vulnerable = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_hp) == (10, 19)
    assert (played.player_weak, played.enemy_vulnerable) == (0, 0)


def test_brilliance_encoder_exposes_resource_hit_count_and_damage():
    for card, damage in ((BRILLIANCE, 2), (BRILLIANCE.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE_PER_RESOURCE
                   and token.resource == Resource.MIRACLES
                   and token.amount == pytest.approx(math.log1p(damage))
                   for token in tokens)
        assert any(token.kind == 86 and token.resource == Resource.MIRACLES
                   for token in tokens)
        assert {token.resource for token in tokens if token.kind == 184} == {
            Resource.PLAYER_WEAK, Resource.ENEMY_VULNERABLE}
