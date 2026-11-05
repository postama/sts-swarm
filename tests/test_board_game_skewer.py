from math import log1p

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EnemyDefinition, PlayCard, Resource,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SKEWER
from spire_rl.game.content.board_game.powers import SPIKER
from spire_rl.game.definitions import EffectType, Target


def test_skewer_base_uses_x_plus_one_separate_hits_against_block():
    assert CARDS[SKEWER.key] is SKEWER
    state = new_game(deck=(SKEWER.key,), cards={SKEWER.key: SKEWER}, hand_size=1,
                     enemy_hp=10)
    state.enemy_block = 1
    assert PlayCard(0, x_energy=2) in legal_actions(state)
    after = step(state, PlayCard(0, x_energy=2))
    assert (after.enemy_hp, after.enemy_block, after.energy) == (8, 0, 1)
    assert (state.enemy_hp, state.enemy_block) == (10, 1)


def test_skewer_vulnerable_applies_to_each_hit_but_spends_one_stack():
    state = new_game(deck=(SKEWER.key,), cards={SKEWER.key: SKEWER}, hand_size=1,
                     enemy_hp=10)
    state.enemy_vulnerable = 1
    after = step(state, PlayCard(0, x_energy=2))
    assert (after.enemy_hp, after.enemy_vulnerable) == (4, 0)


def test_upgraded_skewer_zero_hit_still_uses_attack_statuses():
    upgraded = SKEWER.upgrade
    assert upgraded is not None and CARDS[upgraded.key] is upgraded
    state = new_game(deck=(upgraded.key,), cards={upgraded.key: upgraded}, hand_size=1,
                     enemy_hp=10)
    state.player_weak = 1
    state.enemy_vulnerable = 1
    after = step(state, PlayCard(0, x_energy=0))
    assert (after.enemy_hp, after.player_weak, after.enemy_vulnerable) == (10, 0, 0)
    tokens = mechanic_tokens(upgraded)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY and token.x_repeat_per_energy > 0
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(upgraded).shape == (16,)


def test_upgraded_skewer_zero_hit_reaches_spiker_without_dealing_damage():
    upgraded = SKEWER.upgrade
    assert upgraded is not None
    enemy = EnemyDefinition("skewer_zero_hit_spiker", 10, 0,
                            prebattle_effects=(Effect(EffectType.APPLY_POWER, 1,
                                                      Target.ENEMY, power=SPIKER),))
    state = new_game(deck=(), cards={upgraded.key: upgraded}, enemy=enemy,
                     player_hp=20)
    state.hand = [upgraded.key]
    result = step(state, PlayCard(0, x_energy=0))
    assert (result.enemy_hp, result.player_hp) == (10, 19)
    assert any(token.kind == 184 for token in mechanic_tokens(upgraded))


def test_skewer_hits_chosen_enemy_repeatedly_with_strength_and_block():
    for card, damage, hits in ((SKEWER, 1, 3), (SKEWER.upgrade, 2, 2)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0)))
        state.hand = [card.key]
        state.player_strength = 1
        state.enemy_members[1].block = 2
        result = step(state, PlayCard(0, x_energy=2, enemy_index=1))
        assert [enemy.hp for enemy in result.enemy_members] == [
            20, 20 - (hits * (damage + 1) - 2)]
        assert result.enemy_members[1].block == 0
        assert result.energy == state.energy - 2

        token = next(token for token in mechanic_tokens(card)
                     if token.effect_type == EffectType.DEAL_DAMAGE)
        assert token.resource == Resource.ENEMY_HP
        assert token.amount == log1p(damage)
        assert token.x_repeat_per_energy == log1p(1)
        assert token.x_bonus_repeats == log1p(hits - 2)
