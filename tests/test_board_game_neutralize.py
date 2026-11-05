from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, EnemyDefinition, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, NEUTRALIZE


def test_neutralize_reduces_next_enemy_attack():
    state = new_game(deck=(NEUTRALIZE.key,), cards=CARDS,
                     enemy_attack=2, hand_size=1)
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_weak, played.energy) == (29, 1, 3)
    result = step(played, EndTurn())
    assert (result.player_hp, result.enemy_weak) == (29, 0)


def test_upgraded_neutralize_deals_two_and_applies_weak():
    upgraded = NEUTRALIZE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_weak) == (28, 1)


def test_neutralize_targets_one_enemy_and_encodes_damage_then_weak():
    for card, damage in ((NEUTRALIZE, 1), (NEUTRALIZE.upgrade, 2)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.enemy_members[1].block = 1
        result = step(state, PlayCard(0, enemy_index=1))
        assert [(enemy.hp, enemy.block, enemy.weak)
                for enemy in result.enemy_members] == [
                    (10, 0, 0), (10 - (damage - 1), 0, 1)]
        assert result.energy == state.energy

        effects = [token for token in mechanic_tokens(card) if token.kind == 5]
        assert [token.effect_type for token in effects] == [
            EffectType.DEAL_DAMAGE, EffectType.APPLY_WEAK]
        assert [token.target for token in effects] == [Target.ENEMY, Target.ENEMY]
        assert [token.resource for token in effects] == [
            Resource.ENEMY_HP, Resource.ENEMY_WEAK]
        assert [token.amount for token in effects] == [log1p(damage), log1p(1)]
